# frozen_string_literal: true

require "erb"
require "fileutils"
require "json"

# The SDKs' generator: schema/anfs.openrpc.json (bin/export-schema) read into a tree of tools,
# their command groups and methods, then rendered by one language's ERB templates
# (generator/templates/<language>/). The model knows no language; a language module
# (generator/lib/anfs_sdk_generator/<language>.rb) names things and renders the files.
module AnfsSdkGenerator
  TEMPLATES = File.expand_path("../templates", __dir__)

  # One param of a method, by name, as the schema has it; role its x-anfs-param (flag, value,
  # arg, filter, list, ...: core's methods.sh); sensitive, a secret's (x-anfs-sensitive: core's
  # cli_cmd --sensitive)
  Param = Data.define(:name, :description, :required, :schema, :role, :sensitive) do
    def self.from(json)
      new(name: json.fetch("name"), description: json["description"].to_s, required: json["required"] == true,
          schema: json["schema"] || {}, role: json["x-anfs-param"], sensitive: json["x-anfs-sensitive"] == true)
    end

    def sensitive? = sensitive

    # A list's filter of its rows (--<key>); an option of a key's name is the option's (dsm's and
    # dsm item's --store, the store a list reads), no filter
    def filter? = role == "filter"

    def kind = schema["x-anfs-kind"]
    def arg = schema["x-anfs-arg"]
    # A value option given more than once (--opt "--link REF..."): an array
    def repeat? = schema["x-anfs-repeat"] == true
  end

  # One method: its name on the wire (dsm.show), its words (dsm, show), its docs, params and
  # result; the tool that runs it (dsm, or "anfs work" for anfs.work.*), its package and source,
  # as rpc.discover names them; its stability, stable or experimental (x-anfs-stability: anything
  # but stable is experimental). streaming and rpc_timeout are the API's (a block, and the
  # client's timeout, in the SDKs), so they are no params here: streaming? and limited? say
  # whether the method takes them, most its x-anfs-timeout (nil: the API's default).
  API_PARAMS = %w[streaming rpc_timeout].freeze
  Method = Data.define(:name, :words, :summary, :description, :params, :result, :grant, :write_if, :command,
                       :aliases, :streaming, :limited, :most, :tool, :package, :source, :stability) do
    def self.from(json)
      all = json.fetch("params")
      names = all.map { it["name"] }
      params = all.reject { API_PARAMS.include?(it["name"]) }.map { Param.from(it) }
      new(name: json.fetch("name"), words: json.fetch("name").split("."), summary: json["summary"].to_s,
          description: json["description"].to_s, params:, result: json.dig("result", "schema") || {},
          grant: json["x-anfs-grant"].to_s, write_if: json["x-anfs-write-if"], command: json["x-anfs-command"],
          aliases: json["x-anfs-aliases"] || [], streaming: names.include?("streaming"),
          limited: names.include?("rpc_timeout"), most: json["x-anfs-timeout"],
          tool: json.fetch("x-anfs-tool"), package: json["x-anfs-package"], source: json["x-anfs-source"],
          stability: json["x-anfs-stability"] == "stable" ? "stable" : "experimental")
    end

    def leaf = words.last
    def streaming? = streaming
    def limited? = limited
    def stable? = stability == "stable"
  end

  # A tool's own entry in the schema (x-anfs-tools): its summary, description, version, package
  # and source
  ToolInfo = Data.define(:name, :summary, :description, :version, :package, :source) do
    def self.from(name, json)
      new(name:, summary: json["summary"].to_s, description: json["description"].to_s, version: json["version"],
          package: json["package"], source: json["source"])
    end
  end

  # A tool (dsm) or a command group in it (pmm image): its methods and its groups; info, the tool's
  # entry (x-anfs-tools) when one is this node (anfs work's for the group anfs work)
  class Node
    attr_reader :words, :methods, :groups
    attr_accessor :info

    def initialize(words)
      @words = words
      @methods = []
      @groups = {}
      @info = nil
    end

    def word = words.last
    def group(word) = (@groups[word] ||= Node.new([*words, word]))
  end

  # The schema as tools
  class Schema
    attr_reader :version, :title, :tools, :methods, :errors, :schemas

    def self.load(path) = new(JSON.parse(File.read(path)))

    def initialize(doc)
      @version = doc.dig("info", "version").to_s
      @title = doc.dig("info", "title").to_s
      @errors = doc.dig("components", "errors") || {}
      @schemas = doc.dig("components", "schemas") || {}
      @methods = doc.fetch("methods").map { Method.from(it) }
      @tools = {}
      @methods.each { add(it) }
      (doc["x-anfs-tools"] || {}).each { |name, json| node(name.split)&.info = ToolInfo.from(name, json) }
    end

    # A schema with its $ref (#/components/schemas/<name>) followed, once
    def resolve(schema)
      ref = schema.is_a?(Hash) ? schema["$ref"] : nil
      return schema unless ref

      name = ref.delete_prefix("#/components/schemas/")
      @schemas.fetch(name) { raise ArgumentError, "#{ref}: no such schema in components.schemas" }
    end

    private

    # The node of these words (a tool, a group), or nil
    def node(words)
      tool, *groups = words
      groups.reduce(@tools[tool]) { |n, w| n&.groups&.[](w) }
    end

    def add(method)
      tool, *groups, _leaf = method.words
      node = (@tools[tool] ||= Node.new([tool]))
      groups.each { node = node.group(it) }
      node.methods << method
    end
  end

  # Generate one language's files into out (a directory, emptied first); answers the paths written
  def self.generate(schema_path, language, out)
    require_relative "anfs_sdk_generator/#{language}"
    mod = const_get(language.capitalize)
    files = mod.files(Schema.load(schema_path))
    FileUtils.rm_rf(out)
    files.map do |rel, content|
      path = File.join(out, rel)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
      path
    end
  end

  # An ERB template of a language, rendered with the binding bind
  def self.render(language, template, bind)
    ERB.new(File.read(File.join(TEMPLATES, language, "#{template}.erb")), trim_mode: "-").result(bind)
  end

  # Words wrapped at width, each line as given otherwise
  def self.wrap(text, width)
    text.to_s.split("\n").flat_map do |line|
      next [""] if line.strip.empty?

      line.rstrip.split(/(?<=\s)/).each_with_object([+""]) do |word, lines|
        lines << +"" if !lines.last.empty? && (lines.last + word).rstrip.length > width
        lines.last << word
      end.map(&:rstrip)
    end
  end
end
