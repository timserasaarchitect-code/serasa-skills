require 'minitest/autorun'
require 'tmpdir'
require_relative '../scripts/strfast_sketchup'

class PlacementTest < Minitest::Test
  SF = SerasaStrFast
  def setup
    @tmp = Dir.mktmpdir
    @p = JSON.parse(File.read(File.expand_path('../references/frame.json',__dir__)))
    @cols = @p['columns']
    @beam = @p['beams'][0]
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def write(obj, name = 'plan.json')
    path = File.join(@tmp,name)
    File.write(path,JSON.generate(obj))
    path
  end

  def run_check(**kwargs)
    SF.check(write(@p), **kwargs)
  end

  def failed(msg, **options)
    assert_match(msg,assert_raises(ArgumentError) { run_check(**options) }.message)
  end

  def test_nearest_jamb_and_soffit
    a,b,c = run_check[:placement]
    assert_equal(-35,a['shift_mm'])
    assert_equal(65,c['xy'][0][0])
    assert_equal(3900,c['xy'][1][0])
    assert_equal(3835,c['clear_mm'])
    assert_equal([2800,3200],c['z'])
    assert_equal('STR',b['disiplin'])
    assert_equal(run_check,run_check)
  end

  def test_thin_collision_and_locked_axis
    @cols[0].delete('slide')
    @p['avoid'][0]['gap'] = 0
    @p['avoid'][0]['xy'][0][0] = @p['avoid'][0]['xy'][3][0] = 99.99
    failed(/kusen/)
  end

  def test_thin_host
    @p['hosts'][0]['xy'][2][1] = 99.9
    failed(/keluar inti/)
  end

  def test_headroom
    @beam['tops'] = [3100]
    failed(/plafon/)
  end

  def test_lateral_shift
    @p['avoid'] << {'id'=>'pipa','xy'=>[[2000,68],[2050,68],[2050,95],[2000,95]],'z'=>[2900,3000]}
    assert_in_delta(-7,run_check[:placement].last['shift_mm'],0.00001)
    @beam.delete('slide')
    failed(/pipa/)
  end

  def test_insufficient_bearing
    @beam['width'] = 201
    failed(/lebar/)
    @beam['width'] = 150
    @beam['tops'] = [3201]
    failed(/tinggi muka/)
  end

  def test_duplicate_column
    @cols << @cols.last.merge('id'=>'other')
    failed(/other: bentrok/)
  end

  def test_stack
    @p['hosts'][0]['z'][1] = 6400
    @cols << @cols[1].merge('id'=>'K3','z'=>[3200,6400],'below'=>@cols[0]['id']).reject { |k,_| k == 'center' }
    assert_equal([-35,0],run_check[:placement].last['center'])
    @cols.last['z'][0] += 1
    failed(/putus/)
  end

  def test_backtracking
    @p['avoid'].clear
    @p['hosts'][0]['z'][1] = 6400
    @cols << @cols[1].merge('id'=>'K3','z'=>[3200,6400],'below'=>@cols[0]['id']).reject { |k,_| k == 'center' }
    @p['avoid'] << {'id'=>'jendela atas','xy'=>[[40,-50],[150,-50],[150,50],[40,50]],'z'=>[4000,5500]}
    assert_equal(-60,run_check[:placement].first['shift_mm'])
  end

  def test_concave_and_mirrored
    @p['hosts'][0]['xy'].reverse!
    assert_equal(3,run_check[:elements])
    @p['hosts'][0]['xy'].insert(1,[0,0])
    failed(/cekung/)
  end

  def test_rotation_and_true_polygon
    a = Math::PI/6
    rotate = ->(x,y) { [x*Math.cos(a)-y*Math.sin(a), x*Math.sin(a)+y*Math.cos(a)] }
    (@p['hosts']+@p['avoid']).each { |r| r['xy'].map! { |pt| rotate.call(*pt) } }
    @cols.each { |c| c['center'] = rotate.call(*c['center']); c['angle'] = 30 }
    @beam['angle'] = 30
    assert_in_delta(-35,run_check[:placement].first['shift_mm'],1e-5)
    @beam['angle'] = 0
    failed(/sejajar/)
  end

  def test_os_duplicate_or_wrong_type
    @cols[0]['kode'] = @cols[1]['id']
    failed(/duplikat/)
    @cols[0].delete('kode')
    @beam['tipe'] = 'B-2030'
    failed(/ukuran/)
  end

  def test_viewport_world_cm
    @p['protect'] = ['J1']
    @p['origin'] = [10000,2000,500]
    failed(/viewport/)
    j = {'k'=>'J1','b'=>[1002,190,50,1040,210,230]}
    f = write([j],'view.json')
    assert_equal(-80,run_check(viewport:f)[:placement].first['shift_mm'])
    failed(/2 kali/,viewport:write([j,j],'view.json'))
    failed(/0 kali/,viewport:write([],'view.json'))
  end

  def test_class_import
    @p['protect_classes'] = ['kusen','plumbing']
    f = write([{'k'=>'J9','c'=>'kusen','b'=>[2,-10,0,40,10,230]}],'view.json')
    result = run_check(viewport:f)
    assert_equal(-80,result[:placement].first['shift_mm'])
    assert_equal(['plumbing'],result[:classes_without_matches])
    assert_includes(result[:checked_against],'OS/J9')
    failed(/Penghalang OS berubah/,viewport:f,audit:write([],'new.json'))
    failed(/belum berkode/,viewport:write([{'c'=>'kusen'}],'view.json'))
  end

  def test_audit
    rows = run_check[:placement].map do |c|
      x,y = c['xy'].transpose
      {'k'=>c['kode'],'t'=>c['tipe'],'lv'=>c['level'],'r'=>c['ruang'],'fase'=>'baru',
       'b'=>[x.min,y.min,c['z'][0],x.max,y.max,c['z'][1]].map { |v| v / 10.0 }}
    end
    assert_equal(3,run_check(audit:write(rows,'audit.json'))[:os_verified])
    rows[0]['b'][0] += 0.1
    failed(/selisih/,audit:write(rows,'audit.json'))
  end

  def test_corner_two_beam_directions
    @p['hosts'] << {'id'=>'sayap','xy'=>[[-300,-100],[300,-100],[300,4300],[-300,4300]],'z'=>[0,3200]}
    @cols << @cols.last.merge('id'=>'K3','host'=>'sayap','center'=>[-35,4000])
    @p['beams'] << @beam.merge('id'=>'B2','angle'=>90,'host'=>'sayap','supports'=>['K3',@cols[0]['id']])
    b = run_check[:placement].last
    assert_in_delta(3800,b['clear_mm'],0.001)
    assert_in_delta(-35,b['center'][0],0.001)
  end

  def test_v1_unchanged
    @p = JSON.parse(File.read(File.expand_path('../references/sketchup-batch.md',__dir__)).split("```json").last.split("```").first)
    assert_equal(3,run_check[:elements])
    @p['elements'] << @p['elements'].first.dup
    failed(/duplikat/)
  end
end
