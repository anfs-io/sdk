# frozen_string_literal: true

require_relative "ruby_results"

module AnfsSdkGenerator
  # The Ruby SDK's generated part (ruby/lib/anfs/sdk/generated/): a class per tool
  # (Anfs::SDK::Tools::Dsm), one nested per command group (Tools::Pmm::Image), a method per
  # command with the params as keywords, its docs from the schema's descriptions, and a result
  # class per method whose result the schema declares (a list's columns, a detail's keys; Data,
  # frozen, built by Anfs::SDK::Result), which the method returns (a list: an Array of them); a
  # method whose result is open returns the JSON as it is. tools.rb requires them and defines the
  # client's accessors (client.dsm), SCHEMA_VERSION and GRANTS.
  module Ruby
    LANGUAGE = "ruby"
    WIDTH = 100
    # Names a generated method may not take: Tool's, and a tool's name: Client's
    RESERVED = %w[call initialize send class method object_id].freeze
    CLIENT = %w[call close with url grant timeout transport].freeze
    KEYWORDS = %w[
      alias and begin break case class def defined? do else elsif end ensure false for if in module
      next nil not or redo rescue retry return self super then true undef unless until when while yield
    ].freeze
    # A result's field named as one of these overrides it in the Data: Data#members is the one
    # the schema has (a field is only read by its name, never through members); clone is anfs
    # source list's (a result is a frozen value: nothing clones it)
    SHADOWS = %w[members clone].freeze
    OBJECT_METHODS = (Object.instance_methods | Data.instance_methods).map(&:to_s).freeze
    TYPES = { "string" => "String", "number" => "Numeric", "integer" => "Integer", "boolean" => "Boolean",
              "null" => "nil", "object" => "Hash" }.freeze

    extend Results

    module_function

    def files(schema)
      @schema = schema
      out = { "tools.rb" => AnfsSdkGenerator.render(LANGUAGE, "tools.rb", binding) }
      schema.tools.each_value do |tool|
        out["tools/#{file_name(tool.word)}.rb"] = AnfsSdkGenerator.render(LANGUAGE, "tool.rb", binding)
      end
      out
    end

    # A class (and its groups) as Ruby, indented by depth levels
    def klass(node, depth)
      indent(AnfsSdkGenerator.render(LANGUAGE, "class.rb", binding), depth)
    end

    # A class's members, a blank line between each: its groups' accessors, its methods, its groups
    def members(node)
      parts = node.groups.each_value.map { group_accessor(it) }
      parts += node.methods.filter_map { result_class(it) }
      parts += node.methods.map { define(it) }
      parts += node.groups.each_value.map { klass(it, 0) }
      indent("#{parts.map(&:chomp).join("\n\n")}\n", 1)
    end

    def group_accessor(group)
      id = identifier(group.word)
      "# The #{group.words.join(" ")} commands\ndef #{id}\n  @#{id} ||= #{class_name(group.word)}.new(@client)\nend\n"
    end

    def define(method)
      AnfsSdkGenerator.render(LANGUAGE, "method.rb", binding)
    end

    def indent(text, depth)
      text.lines.map { it.strip.empty? ? "\n" : ("  " * depth) + it }.join
    end

    def file_name(word) = identifier(word)

    def tool_name(word)
      id = identifier(word)
      raise ArgumentError, "the tool #{word} is named as the client's #{id}" if (RESERVED + CLIENT).include?(id)

      id
    end

    def class_name(word) = identifier(word).split("_").map(&:capitalize).join

    # A word as a Ruby name: each run of what is not a letter or a digit one _, none at either end
    # (wsm exec's [-- cmd...], on the wire "__ cmd", is cmd)
    def identifier(name)
      id = name.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
      id = "_#{id}" if id.match?(/\A\d/)
      raise ArgumentError, "#{name}: not a Ruby name" unless id.match?(/\A[a-z_][a-z0-9_]*\z/)

      id
    end

    # A command named as one of the runtime's methods (agm session send) takes a trailing _ (agm.session.send_):
    # Tool's own (Ruby's send) stays what it is, and the command is still a method
    def method_name(method)
      id = identifier(method.leaf)
      RESERVED.include?(id) ? "#{id}_" : id
    end

    def param_name(param) = identifier(param.name)

    # A param's value in the method's body: a keyword as a local, unless it is a Ruby keyword; a
    # repeatable one as an array (one value or several), nil left out
    def param_value(param)
      id = param_name(param)
      local = KEYWORDS.include?(id) ? "binding.local_variable_get(:#{id})" : id
      param.repeat? ? "#{local} && Array(#{local})" : local
    end

    def signature(method)
      block = method.streaming? ? ["&"] : []
      return block.empty? ? "" : "(&)" if method.params.empty?

      # the required keywords first (Ruby's order), the rest as the schema has them
      args = method.params.partition(&:required).flatten.map { "#{param_name(it)}:#{" nil" unless it.required}" }
      check_unique(method, args.map { it[/\A[a-z0-9_]+/] })
      "(\n#{[*args, *block].map { "  #{it}" }.join(",\n")}\n)"
    end

    def check_unique(method, names)
      dup = names.tally.find { _2 > 1 }
      raise ArgumentError, "#{method.name}: two params are #{dup.first} in Ruby" if dup
    end

    def params_hash(method)
      return "{}" if method.params.empty?

      pairs = method.params.map { "#{it.name.inspect} => #{param_value(it)}" }
      "{\n#{pairs.map { "  #{it}" }.join(",\n")}\n}"
    end

    # A class's comment: the tool's summary and description (x-anfs-tools), its package, then what
    # it holds; a group's: what it holds
    def class_docs(node)
      info = node.info
      return "# #{holds(node)}" unless info

      lines = AnfsSdkGenerator.wrap(info.summary.empty? ? info.name : info.summary, WIDTH - 6)
      lines += ["", *AnfsSdkGenerator.wrap(info.description, WIDTH - 6)] unless info.description.strip.empty?
      package = info.package ? " (#{info.package})" : ""
      lines += ["", *AnfsSdkGenerator.wrap("The tool #{info.name}#{package}. #{holds(node)}.", WIDTH - 6)]
      lines.map { it.empty? ? "#" : "# #{it}" }.join("\n")
    end

    # What a class holds: its methods and its groups
    def holds(node)
      text = "#{node.words.join(" ")}: #{node.methods.size} method#{"s" unless node.methods.size == 1}"
      node.groups.empty? ? text : "#{text}, the groups #{node.groups.keys.join(", ")}"
    end

    # The JSON Schema of a value as a YARD type
    def type(schema)
      schema = @schema.resolve(schema) if @schema
      return "Object" if schema.nil? || schema.empty?

      list = schema["anyOf"] ? schema["anyOf"].map { type(it) } : Array(schema["type"]).map { type_name(it, schema) }
      list = list.flat_map { it.split(", ") }.uniq
      list.empty? ? "Object" : list.join(", ")
    end

    def type_name(name, schema)
      name == "array" ? "Array<#{type(schema["items"])}>" : TYPES.fetch(name, "Object")
    end

    # The comment above a method: summary, description, the command and grant, its stability,
    # params, result
    def docs(method)
      lines = AnfsSdkGenerator.wrap(method.summary, WIDTH)
      unless method.description.strip.empty? || method.description.strip == method.summary.strip
        lines += ["", *AnfsSdkGenerator.wrap(method.description, WIDTH)]
      end
      lines += ["", *AnfsSdkGenerator.wrap(provenance(method), WIDTH)]
      lines += [*AnfsSdkGenerator.wrap(stability(method), WIDTH), ""]
      method.params.each { lines += param_doc(it) }
      lines += AnfsSdkGenerator.wrap("@return [#{return_type(method)}] #{result_doc(method)}".rstrip, WIDTH)
      if method.streaming?
        lines += ["@yield [Anfs::SDK::Output] with a block (a streaming call): each line as it comes; the result",
                  "  is then {\"exit\" => 0}"]
      end
      lines.map { it.empty? ? "#" : "# #{it}" }.join("\n")
    end

    def provenance(method)
      text = "Method #{method.name}"
      text += " (#{method.tool} #{method.command}" if method.command
      text += "; aliases: #{method.aliases.join(", ")}" if method.command && method.aliases.any?
      text += ")" if method.command
      grant = method.write_if ? "read, write with #{method.write_if}" : method.grant
      # cli_cmd --grant terminal: listed, never run
      grant = "terminal (it needs a person at a terminal: raises NeedsTerminal)" if grant == "terminal"
      "#{text}. Grant: #{grant}.#{" Package: #{method.package}." if method.package}"
    end

    # The compatibility policy (core AGENTS.md, "The toolkit API"; README.md, Versions)
    def stability(method)
      return "Stable: before 1.0 it breaks only with a release note, then only in a major release." if method.stable?

      "Experimental: it may change or go in any release."
    end

    def param_doc(param)
      notes = []
      notes << "required" if param.required
      notes << "the argument #{param.arg}" if param.arg
      notes << param.kind if param.kind
      notes << "repeatable" if param.repeat?
      notes << "on the wire: #{param.name}" if param.name != param_name(param)
      text = [param.description.strip, notes.empty? ? nil : "(#{notes.join("; ")})"].compact.reject(&:empty?).join(" ")
      first, *rest = AnfsSdkGenerator.wrap("@param #{param_name(param)} [#{type(param.schema)}] #{text}".rstrip, WIDTH)
      [first, *rest.map { "  #{it}" }]
    end
  end
end
