# Shared by mutants.rb and added.rb.
require "prism"

# Places in a file where one small edit plants a bug: [byte offset, length, replacement, line, method, what].
class Sites < Prism::Visitor
  CALLS = { "==" => "!=", "!=" => "==", ">" => ">=", ">=" => ">", "<" => "<=", "<=" => "<",
            "present?" => "blank?", "blank?" => "present?", "any?" => "none?", "none?" => "any?" }.freeze
  WORDS = { "&&" => "||", "||" => "&&", "and" => "or", "or" => "and", "if" => "unless", "unless" => "if" }.freeze

  attr_reader :found

  def initialize
    super
    @found = []
    @method = nil
  end

  def visit_def_node(node)
    outer, @method = @method, node.name.to_s
    super
  ensure
    @method = outer
  end

  def visit_call_node(node)
    swap(node.message_loc, CALLS[node.name.to_s]) if node.message_loc && CALLS.key?(node.name.to_s) && node.message_loc.slice == node.name.to_s
    super
  end

  def visit_and_node(node) = word(node.operator_loc) || super

  def visit_or_node(node) = word(node.operator_loc) || super

  def visit_true_node(node) = swap(node.location, "false") || super

  def visit_false_node(node) = swap(node.location, "true") || super

  def visit_if_node(node)
    word(node.if_keyword_loc) if node.if_keyword_loc && node.if_keyword_loc.slice == "if" && !node.subsequent.is_a?(Prism::IfNode)
    super
  end

  def visit_unless_node(node)
    word(node.keyword_loc)
    super
  end

  private

  def word(loc) = swap(loc, WORDS[loc.slice])

  def swap(loc, to)
    @found << [loc.start_offset, loc.length, to, loc.start_line, @method, "#{loc.slice} → #{to}"] if @method && to
    nil
  end
end
