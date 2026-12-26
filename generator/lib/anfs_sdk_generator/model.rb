# frozen_string_literal: true

require_relative "ruby"

module AnfsSdkGenerator
  # anfs-model's generated part (model/lib/anfs/model/generated/, anfs-sbfx0): an ActiveModel
  # class per noun whose commands have list and show (the grammar: list is where, show find,
  # create create, update save, remove destroy; every other verb a method, on the record when it
  # takes the key), Anfs::Model::<Tool>::<Noun>, and Anfs::<Noun> for a noun one tool alone has.
  # What the grammar cannot say is OVERRIDES here (a key, a name, a version) and the runtime's
  # overrides/ (the space tree).
  module Model
    LANGUAGE = "model"

    # What the grammar cannot say, by noun: the key's field when the show's argument names none
    # (wsm repo show's spec-or-repository), a name for a noun the command implies (stm's stack),
    # the field that is the record's version when it is not version (dsm record's blob: its
    # version is the store's)
    OVERRIDES = {
      "wsm.repo" => { key: "repository" },
      "stm" => { name: "Stack" },
      "dsm.record" => { version: "blob" }
    }.freeze

    # The groups that are no records: a tool's settings (show a string, update no key)
    NOT_RECORDS = %w[config].freeze

    # The names Anfs:: has already (the SDK, the ui-kit, the ui): a noun of one of these stays
    # Anfs::Model::<Tool>::<Noun> only (the ui-kit's tests hold it so)
    TAKEN = %w[
      Catalog Clock Collections Kind Kinds Model Plugin Plugins Request Result SDK Store UIKit
    ].freeze

    # The params that say how, never what: no filter, no scope
    HOW = %w[yes streaming sort columns limit after offset].freeze

    # What a verb may not be named as on a record or its class (a record's own, Ruby's, ActiveModel's)
    INSTANCE_TAKEN = %w[
      attributes changes changed errors model_name valid? validate save destroy reload persisted? key
      scope client hash freeze display method send class object_id inspect then tap preloaded
    ].freeze
    CLASS_TAKEN = %w[
      new all where order limit first find find_by exists? create create! preload model attributes
      client spec where_param has_many association where_as wire scope_params name send class
    ].freeze

    module_function

    def files(schema)
      @schema = schema
      Ruby.instance_variable_set(:@schema, schema)
      models = schema.tools.each_value.flat_map { nouns(it) }
      out = {}
      models.group_by(&:tool).each { |tool, list| out["#{tool}.rb"] = render("tool.rb", binding) }
      out["models.rb"] = render("models.rb", binding)
      out
    end

    # One model: its noun's words, tool, the names it is defined by, its spec and its verbs
    Noun = Data.define(:words, :tool, :class_name, :alias_name, :key, :list, :show, :create, :update,
                       :remove, :scope, :version, :attributes, :renamed, :verbs, :summary)
    Verb = Data.define(:name, :method, :key_param, :scope, :summary, :instance)

    def nouns(node)
      own = node.methods.map(&:leaf)
      found = own.include?("list") && own.include?("show") ? [noun(node)].compact : []
      found + node.groups.each_value.flat_map { nouns(it) }
    end

    def noun(node)
      words = node.words
      return if NOT_RECORDS.include?(words.last)

      methods = node.methods.to_h { [it.leaf, it] }
      list = methods.fetch("list")
      show = methods.fetch("show")
      override = OVERRIDES.fetch(words.join("."), {})
      args = show.params.select(&:arg)
      return unless args.size == 1

      key_param = args.first.name
      rows = fields(list)
      detail = fields(show)
      key = override[:key] || key_field(key_param, rows)
      return unless key

      filters = list.params.map(&:name).select { rows.include?(it) } - HOW
      options = list.params.map(&:name) - filters - %w[yes streaming]
      scope = (list.params.map(&:name) & show.params.map(&:name)) - filters - [key_param] - HOW
      all = (rows + detail).uniq
      renamed = all.select { INSTANCE_TAKEN.include?(it) || Base::RESERVED.include?(it) }
                   .to_h { [it, "#{it}_field"] }
      version = override[:version] || ("version" if all.include?("version"))
      keys = [key_param, key, *[methods["update"], methods["remove"]].compact.map { key_arg(it) }].compact.uniq
      verbs = (methods.keys - %w[list show create update remove]).map { verb(methods[it], keys, scope) }
      Noun.new(words:, tool: words.first, class_name: class_name(node, override), alias_name: nil,
               key:, list: { method: list.name, filters:, options: },
               show: { method: show.name, key: key_param, params: names(show) },
               create: methods["create"] && create_spec(methods["create"], [key_param, key]),
               update: methods["update"] && update_spec(methods["update"]),
               remove: methods["remove"] && { method: methods["remove"].name, key: key_arg(methods["remove"]),
                                              params: names(methods["remove"]) },
               scope:, version:, attributes: all.map { renamed.fetch(it, it) }, renamed:, verbs:,
               summary: list.summary)
    end

    # A verb: on the record when one of its arguments is the key (the show's, the update's or
    # the remove's argument, or the key's field), else on the class
    def verb(method, keys, scope)
      arg = method.params.find { it.arg && keys.include?(it.name) }
      taken = arg ? INSTANCE_TAKEN : CLASS_TAKEN
      name = Ruby.method_name(method)
      name = "#{name}_" if taken.include?(name)
      Verb.new(name:, method: method.name, key_param: arg&.name, scope: scope & names(method),
               summary: method.summary, instance: !arg.nil?)
    end

    def key_field(param, rows)
      return param if rows.include?(param)

      "id" if %w[ref id].include?(param) && rows.include?("id")
    end

    # A write's argument the key goes in (its first x-anfs-arg that is no assignment)
    def key_arg(method) = method.params.find { it.arg && it.name != "assignment" }&.name

    # A create's: the param its key goes in when it names its record (wsm create's space), none
    # when the command gives it one (wim create's id, from its title)
    def create_spec(method, keys)
      fields = method.params.find { it.name == "field" && it.kind == "key=value" }&.name
      { method: method.name, key: key_arg(method).then { keys.include?(it) ? it : nil }, params: names(method),
        fields: }
    end

    def update_spec(method)
      assignment = method.params.find { it.name == "assignment" }&.name
      { method: method.name, key: key_arg(method), params: names(method), assignment:,
        if: (method.params.any? { it.name == "if" } ? "if" : nil) }
    end

    def names(method) = method.params.map(&:name)

    # The fields of a method's declared result (a list's row, a show's object)
    def fields(method)
      _, object = Ruby.result_shape(method.result)
      object ? object["properties"].keys : []
    end

    def class_name(node, override)
      return override[:name] if override[:name]

      node.words.drop(1).map { Ruby.class_name(it) }.join
    end

    def tool_module(tool) = Ruby.class_name(tool)

    # Anfs::<Noun> for each noun (its last word) one tool alone has and Anfs:: has not
    def aliases(models)
      models.group_by { leaf_name(it) }.select { |name, list| list.size == 1 && !TAKEN.include?(name) }
            .map { |name, list| [name, "::Anfs::Model::#{tool_module(list.first.tool)}::#{list.first.class_name}"] }
            .sort
    end

    def leaf_name(noun) = OVERRIDES.dig(noun.words.join("."), :name) || Ruby.class_name(noun.words.last)

    def render(template, bind)
      Ruby.instance_variable_set(:@schema, @schema)
      AnfsSdkGenerator.render(LANGUAGE, template, bind)
    end

    # A value as Ruby, indent spaces in: a list of words %w[], wrapped; a Hash a keyword per line
    def ruby(value, indent = 0)
      case value
      when Hash then hash_literal(value, indent)
      when Array then words_literal(value, indent)
      else value.inspect
      end
    end

    def hash_literal(hash, indent)
      inner = " " * (indent + 2)
      entries = hash.map { |key, value| "#{inner}#{key}: #{ruby(value, indent + 2)}" }
      "{\n#{entries.join(",\n")}\n#{" " * indent}}"
    end

    def words_literal(words, indent)
      return "[]" if words.empty?
      return words.inspect unless words.all? { it.is_a?(String) && it.match?(/\A\S+\z/) }

      one = "%w[#{words.join(" ")}]"
      return one if indent + one.size + 20 <= Ruby::WIDTH

      lines = AnfsSdkGenerator.wrap(words.join(" "), Ruby::WIDTH - indent - 2)
      "%w[\n#{lines.map { "#{" " * (indent + 2)}#{it}" }.join("\n")}\n#{" " * indent}]"
    end

    def docs(text, indent) = AnfsSdkGenerator.wrap(text, Ruby::WIDTH - indent - 2).map { it.empty? ? "#" : "# #{it}" }

    # The names a record may not take (the runtime's Base::RESERVED, without loading it)
    module Base
      RESERVED = %w[
        attributes changes changed errors model_name save destroy reload key scope client hash freeze
        display method send class object_id inspect then tap
      ].freeze
    end
  end
end
