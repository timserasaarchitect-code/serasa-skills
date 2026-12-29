# Offline test doubles for the transaction and attribute contract only.
require 'minitest/autorun'
require_relative '../scripts/strfast_sketchup'

class Numeric
  def mm
    self / 25.4
  end
end

module Geom
  Point3d = Struct.new(:x,:y,:z)
end

module Sketchup
  class ComponentInstance; end
  class Entities < Array
    def add_group
      group = Group.new
      self << group
      group
    end

    def add_face(points)
      raise 'Simulasi geometri gagal' if Sketchup.active_model.fail
      self << points
      Struct.new(:normal) do
        def valid?; true; end
        def reverse!; end
      end.new([0,0,1])
    end
  end

  class Group
    attr_accessor :name
    attr_reader :entities
    def initialize
      @attributes = {}
      @entities = Entities.new
    end
    def set_attribute(dict,key,val); @attributes[[dict,key]] = val; end
    def get_attribute(dict,key); @attributes[[dict,key]]; end
    def volume; 1; end
    def manifold?; true; end
    def persistent_id; 7; end
  end

  class Model
    attr_accessor :fail, :active_path
    attr_reader :events,:entities
    def initialize
      @events = []
      @entities = Entities.new
    end
    def path; 'copy.skp'; end
    def start_operation(*); @events << :start; end
    def commit_operation; @events << :commit; end
    def abort_operation; @events << :abort; end
  end

  def self.active_model; @model; end
  def self.reset; @model = Model.new; end
end

class AdapterTest < Minitest::Test
  SF = SerasaStrFast
  DEMO = File.expand_path('../references/frame.json',__dir__)
  def setup
    @model = Sketchup.reset
    @rev = SF.check(DEMO)[:revision]
  end

  def build
    SF.build(DEMO,expected_model_path:'copy.skp',checked_revision:@rev)
  end

  def test_writes_metadata_to_leaves
    assert_equal(@rev,build[:revision])
    assert_equal([:start,:commit],@model.events)
    root = @model.entities.first
    leaves = root.entities.flat_map { |g| g.entities }
    assert_equal(3,leaves.size)
    assert_nil(root.get_attribute('serasa','kode'))
    assert_equal(['K-2020','K-2020','B-1540'],leaves.map { |g| g.get_attribute('serasa','tipe') })
    leaves.each do |g|
      assert_equal('STR',g.get_attribute('serasa','disiplin'))
      assert_equal(g.get_attribute(SF::TAG,'id'),g.get_attribute('serasa','kode'))
      assert_equal(6,g.entities.size)
    end
    assert_raises(ArgumentError) { build }
  end

  def test_stale_plan
    @rev = 'lama'
    assert_raises(ArgumentError) { build }
    assert_empty(@model.events)
  end

  def test_other_model_or_open_group
    assert_raises(ArgumentError) { SF.build(DEMO,expected_model_path:'source.skp',checked_revision:@rev) }
    @model.active_path = [1]
    assert_raises(ArgumentError) { build }
    assert_empty(@model.events)
  end

  def test_existing_nested_code
    @model.entities.add_group.entities.add_group.set_attribute('serasa','kode','B-1540-L000-A')
    assert_raises(ArgumentError) { build }
    assert_empty(@model.events)
  end

  def test_rollback
    @model.fail = true
    assert_raises(RuntimeError) { build }
    assert_equal([:start,:abort],@model.events)
  end
end
