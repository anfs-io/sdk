# frozen_string_literal: true

module AnfsSdkGenerator
  module Ruby
    # The Ruby generator's result classes: what a method returns when the schema declares its result
    # (a list's columns, a detail's keys), as an Anfs::SDK::Result.define per method; extended into
    # Ruby, so it names things as Ruby does (class_name, type, @schema)
    module Results
      # A result's shape when the schema declares it: [:record, object] (an object with properties) or
      # [:rows, object] (an array of them, or a list's: the array or a Page of it); nil when it is
      # open (anything, a string, Messages, an object without properties)
      def result_shape(schema)
        schema = @schema.resolve(schema)
        return [:record, schema] if declared_object?(schema)
        return result_shape(schema["anyOf"].first) if list_result?(schema)

        items = schema["items"] && @schema.resolve(schema["items"])
        return [:rows, items] if Array(schema["type"]).include?("array") && declared_object?(items)

        nil
      end

      # A list's result: anyOf its rows' array and a Page (core's methods.sh, a --table's)
      def list_result?(schema)
        branches = schema["anyOf"]
        branches.is_a?(Array) && branches.size == 2 && branches.last == { "$ref" => "#/components/schemas/Page" }
      end

      # Whether the method's result is a list's, which a page of comes as (limit, after or offset)
      def paged?(method) = list_result?(@schema.resolve(method.result))

      def declared_object?(schema)
        schema.is_a?(Hash) && Array(schema["type"]).include?("object") &&
          schema["properties"].is_a?(Hash) && !schema["properties"].empty?
      end

      def result_constant(method) = "#{class_name(method.leaf)}Result"

      # The Result.define of a method with a declared result, with its docs
      def result_class(method)
        kind, object = result_shape(method.result)
        return unless kind

        lines = AnfsSdkGenerator.wrap("The result of #{method.name}: #{kind == :rows ? "a row" : "the object"} " \
                                      "with the fields #{fields_doc(object)}.", WIDTH)
        lines += nested_docs(object, result_constant(method))
        docs = lines.map { it.empty? ? "#" : "# #{it}" }.join("\n")
        "#{docs}\n#{result_constant(method)} = ::Anfs::SDK::Result.define(\n#{fields(object, 1)}\n)\n" \
          "#{kinds(method, object)}"
      end

      # A list of several kinds' rows (x-anfs-kinds: dsm item list's items, units, features, decisions):
      # each kind's keys, declared on the result class (Result::Of#kinds)
      def kinds(method, object)
        kinds = object["x-anfs-kinds"]
        return "" unless kinds.is_a?(Hash) && !kinds.empty?

        pairs = kinds.map do |kind, keys|
          words = AnfsSdkGenerator.wrap(keys.join(" "), WIDTH - 20).map { "    #{it}" }.join("\n")
          "  #{kind.inspect} => %w[\n#{words}\n  ].freeze"
        end
        "#{result_constant(method)}.kinds = {\n#{pairs.join(",\n")}\n}.freeze\n"
      end

      # A result's fields as Ruby keywords, one per line, depth levels in
      def fields(object, depth)
        object["properties"].map { |key, schema| "#{"  " * depth}#{field_name(key)}: #{field_spec(schema, depth)}" }
                            .join(",\n")
      end

      # A field's Ruby name: the wire key, with a trailing _ when every object has a method of that
      # name (class_ for class; the runtime's Result.wire_key reads it back)
      def field_name(key)
        raise ArgumentError, "#{key}: not a Ruby name" unless key.match?(/\A[a-z_][a-z0-9_]*\z/)
        return "#{key}_" if (OBJECT_METHODS - SHADOWS).include?(key)

        key
      end

      # How the runtime reads a field: nil (as it is), :array (as it is, [] when absent), a nested
      # object (Result.one), a list of them (Result.many)
      def field_spec(schema, depth)
        schema = @schema.resolve(schema)
        return nested_spec("one", schema, depth) if declared_object?(schema)

        items = schema["items"] && @schema.resolve(schema["items"])
        return nested_spec("many", items, depth) if schema["type"] == "array" && declared_object?(items)

        schema["type"] == "array" ? ":array" : "nil"
      end

      def nested_spec(kind, object, depth)
        "::Anfs::SDK::Result.#{kind}(\n#{fields(object, depth + 1)}\n#{"  " * depth})"
      end

      # The fields with their types: "id (String, nil), after (Array<String>)"
      def fields_doc(object)
        object["properties"].map do |key, schema|
          name = field_name(key)
          "#{name} (#{field_type(schema)}#{"; on the wire: #{key}" if name != key})"
        end.join(", ")
      end

      def field_type(schema)
        schema = @schema.resolve(schema)
        return "Hash" if declared_object?(schema)

        items = schema["items"] && @schema.resolve(schema["items"])
        return "Array<Hash>" if schema["type"] == "array" && declared_object?(items)

        type(schema)
      end

      # What each nested object holds, by the constant the runtime gives it
      def nested_docs(object, path)
        object["properties"].flat_map do |key, schema|
          schema = @schema.resolve(schema)
          items = schema["items"] && @schema.resolve(schema["items"])
          nested, name = if declared_object?(schema) then [schema, key]
                         elsif schema["type"] == "array" && declared_object?(items) then [items, "#{key}_item"]
                         end
          next [] unless nested

          const = "#{path}::#{name.split("_").map(&:capitalize).join}"
          ["", *AnfsSdkGenerator.wrap("#{const}: #{fields_doc(nested)}.", WIDTH), *nested_docs(nested, const)]
        end
      end

      # A method's result class by its path from Tools (Tools::Pmm::Image::ListResult), in [ ] for a
      # list
      def result_ref(method)
        kind, = result_shape(method.result)
        path = ["Tools", *method.words[...-1].map { class_name(it) }, result_constant(method)].join("::")
        kind == :rows ? "[#{path}]" : path
      end

      # The YARD type a method returns: its result class (an Array of them for a list), else the
      # JSON's as the schema says
      def return_type(method)
        kind, = result_shape(method.result)
        return type(method.result) unless kind

        return result_constant(method) unless kind == :rows

        paged?(method) ? "Array<#{result_constant(method)}>, Anfs::SDK::Page" : "Array<#{result_constant(method)}>"
      end

      def result_doc(method)
        kind, = result_shape(method.result)
        if kind == :rows && paged?(method)
          return "a row each: the fields are #{result_constant(method)}'s; given limit, after or offset, a Page " \
                 "of them (rows, total, offset, next_cursor; each_page)"
        end
        return "#{kind == :rows ? "a row each" : "a frozen Data"}: the fields are #{result_constant(method)}'s" if kind

        schema = method.result
        return "an action's messages (its JSON Lines), or the text it printed" if schema["$ref"]&.end_with?("/Messages")

        "as the JSON has it (no result declared)#{" (a Hash)" if schema.empty?}"
      end
    end
  end
end
