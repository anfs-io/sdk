# frozen_string_literal: true

module AnfsSdkGenerator
  module Model
    # What a noun's commands say of its model (Model extends it): its key and its parents, its
    # reads (the list, the show, the scope, the fields), its writes, its attributes and secrets
    module Grammar
      # The param its key goes in, the key's field it names (none: no model) and the arguments
      # before it (its parents). Its show's last argument; with no show, its writes' (their
      # argument of its own word, else their first), else none: its rows' own word, id or name
      def keys_of(node, methods, override)
        rows = fields(methods.fetch("list"))
        show = methods["show"]
        args = key_args(show || methods.values_at("remove", "update").compact.first)
        return [] if show && args.empty?

        key_param = show ? args.last : args.find { it == node.word } || args.first
        key = override[:key] || (key_field(key_param, rows, record_fields(show)) if key_param)
        key ||= ([node.word, "id", "name"] & rows).first unless show
        [key_param, key, args.take_while { it != key_param }]
      end

      # A method's arguments that may hold a key (none is an assignment)
      def key_args(method) = method ? method.params.select { it.arg && it.name != "assignment" }.map(&:name) : []

      # Its list's filters and options, its show (none: a noun found by its list), its scope (its
      # parents, then what its list shares with its show or, with none, its update and remove),
      # its fields and the one that is its version
      def reads(methods, key_param, parents)
        list, show = methods.values_at("list", "show")
        filters = list.params.select(&:filter?).map(&:name) - HOW
        shared = show ? names(show) : methods.values_at("update", "remove").compact.flat_map { names(it) }
        all = (fields(list) + (show ? fields(show) : [])).uniq
        { list: { method: list.name, filters:, options: names(list) - filters - %w[yes streaming] },
          show: show && show_spec(show, key_param, parents),
          scope: (parents + ((names(list) & shared) - filters - [key_param] - HOW)).uniq,
          fields: all, version: ("version" if all.include?("version")) }
      end

      def show_spec(show, key_param, parents)
        spec = { method: show.name, key: key_param, params: names(show) }
        parents.any? ? spec.merge(parents:) : spec
      end

      # Its fields, then its create's own params (none of its scope, its key's, its fields' or a
      # how's), a reserved one renamed
      def attributes_of(methods, reads, writes, key_param)
        all = reads[:fields] + creates_own(methods["create"], writes[:create], reads, key_param)
        renamed = all.select { INSTANCE_TAKEN.include?(it) || Base::RESERVED.include?(it) }.to_h { [it, "#{it}_field"] }
        [all.map { renamed.fetch(it, it) }, renamed]
      end

      def creates_own(method, create, reads, key_param)
        return [] unless create

        names(method) - reads[:fields] - reads[:scope] - HOW - HOW_WRITE - [key_param, create[:key], create[:fields]]
      end

      # Its attributes that hold a secret: its create's and update's x-anfs-sensitive params
      def secrets_of(methods, renamed)
        methods.values_at("create", "update").compact.flat_map { it.params.select(&:sensitive?).map(&:name) }
               .uniq.map { renamed.fetch(it, it) }
      end

      def writes(methods, key_param, key)
        remove = methods["remove"]
        { create: methods["create"] && create_spec(methods["create"], [key_param, key]),
          update: methods["update"] && update_spec(methods["update"], key_param),
          remove: remove && { method: remove.name, key: key_arg(remove, key_param), params: names(remove) } }
      end

      # The field its key is: its param's own when its rows have it and so does its show's record
      # (when it answers one), else its id for a ref or an id: a field no answer fills is no key
      # (dsm item's rows have a ref, a feature's, its show none: its key is its id)
      def key_field(param, rows, shown = [])
        filled = shown.empty? ? rows : rows & shown
        return param if filled.include?(param)

        "id" if %w[ref id].include?(param) && filled.include?("id")
      end

      # The fields of the record a show answers (none when it answers rows or declares nothing)
      def record_fields(method)
        shape, object = method && Ruby.result_shape(method.result)
        shape == :record ? object["properties"].keys : []
      end

      # A write's argument the key goes in: the one named as its show's (or its writes') key
      # param, else its first x-anfs-arg that is no assignment
      def key_arg(method, key_param = nil)
        args = key_args(method)
        args.include?(key_param) ? key_param : args.first
      end

      # A create's: the param its key goes in when it names its record (wsm create's space), none
      # when the command gives it one (dsm item create's id, from its title)
      def create_spec(method, keys)
        fields = method.params.find { it.name == "field" && it.kind == "key=value" }&.name
        key = key_arg(method, keys.first)
        { method: method.name, key: (key if keys.include?(key)), params: names(method), fields: }
      end

      def update_spec(method, key_param)
        assignment = method.params.find { it.name == "assignment" }&.name
        { method: method.name, key: key_arg(method, key_param), params: names(method), assignment:,
          if: (method.params.any? { it.name == "if" } ? "if" : nil) }
      end

      def names(method) = method.params.map(&:name)

      # The fields of a method's declared result (a list's row, a show's object)
      def fields(method)
        _, object = Ruby.result_shape(method.result)
        object ? object["properties"].keys : []
      end
    end
  end
end
