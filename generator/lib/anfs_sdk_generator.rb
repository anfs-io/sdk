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

  # One param of a method, by name, as the schema has it
  Param = Data.define(:name, :description, :required, :schema) do
    def self.from(json)
      new(name: json.fetch("name"), description: json["description"].to_s, required: json["required"] == true,
          schema: json["schema"] || {})
    end

    def kind = schema["x-anfs-kind"]
    def arg = schema["x-anfs-arg"]
  end

  # One method: its name on the wire (dsm.show), its words (dsm, show), its docs, params and
  # result. stream is the API's (a block in the SDKs), so it is no param here: streams says
  # whether the method takes it.
  Method = Data.define(:name, :words, :summary, :description, :params, :result, :grant, :write_if, :command,
                       :aliases, :streams) do
    def self.from(json)
      params = json.fetch("params").reject { it["name"] == "stream" }.map { Param.from(it) }
      new(name: json.fetch("name"), words: json.fetch("name").split("."), summary: json["summary"].to_s,
          description: json["description"].to_s, params:, result: json.dig("result", "schema") || {},
          grant: json["x-anfs-grant"].to_s, write_if: json["x-anfs-write-if"], command: json["x-anfs-command"],
          aliases: json["x-anfs-aliases"] || [], streams: json.fetch("params").any? { it["name"] == "stream" })
    end

    def leaf = words.last
  end

  # A tool (dsm) or a command group in it (pmm image): its methods and its groups
  class Node
    attr_reader :words, :methods, :groups

    def initialize(words)
      @words = words
      @methods = []
      @groups = {}
    end

    def word = words.last
    def group(word) = (@groups[word] ||= Node.new([*words, word]))
  end

  # The schema as tools
  class Schema
    attr_reader :version, :title, :tools, :methods, :errors

    def self.load(path) = new(JSON.parse(File.read(path)))

    def initialize(doc)
      @version = doc.dig("info", "version").to_s
      @title = doc.dig("info", "title").to_s
      @errors = doc.dig("components", "errors") || {}
      @methods = doc.fetch("methods").map { Method.from(it) }
      @tools = {}
      @methods.each { add(it) }
    end

    private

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
