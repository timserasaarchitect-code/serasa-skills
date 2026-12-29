# frozen_string_literal: true

module SerasaStrFast
  # Measured convex footprints extruded vertically. All distances are millimetres.
  class Placement
    include SerasaStrFast
    TINY = 1e-7
    Body = Struct.new(:id, :xy, :low, :high, :gap, :axes)
    Choice = Struct.new(:body, :center, :details)

    def initialize(plan)
      @plan = plan
      @hosts = regions('hosts')
      @avoid = regions('avoid').values
      @placed = {}
      @reasons = Hash.new(0)
      @budget = 50_000
      @specs = {}
      @above = {}
      @order = []
      columns = plan.fetch('columns')
      beams = plan.fetch('beams')
      raise ArgumentError, 'columns dan beams harus berupa daftar, isi minimal satu kolom' unless
        columns.is_a?(Array) && !columns.empty? && beams.is_a?(Array)
      pending = beams.dup
      raise ArgumentError, 'Rangka terlalu besar, bagi per zona' if columns.size + beams.size > 250
      columns.each do |c|
        if c['below'] && !@specs.key?(c['below'])
          raise ArgumentError, "#{c['id']}: kolom bawah harus ada lebih dulu"
        end
        if c.key?('below')
          parent = label(c['below'],'below')
          raise ArgumentError, "#{parent}: cabang kolom perlu detail transfer" if @above.key?(parent)
          @above[parent] = c
        end
        register(c, 'kolom')
      end
      pending.each do |b|
        ids = b.fetch('supports')
        unless ids.is_a?(Array) && ids.size == 2 && ids.uniq.size == 2 && ids.all? { |id| @specs[id] && @specs[id]['role'] == 'kolom' }
          raise ArgumentError, "#{b['id']}: butuh dua ID kolom berbeda"
        end
        register(b, 'balok')
      end
      columns.each do |c|
        @order << c['id']
        ready, pending = pending.partition { |b| (b['supports'] - @order).empty? }
        @order.concat(ready.map { |b| b['id'] })
      end
    end

    def register(data, role)
      id = label(data.fetch('id'), 'id')
      raise ArgumentError, "ID duplikat #{id}" if @specs.key?(id)
      allowed = %w[id host level ruang tipe kode source basis angle slide] +
                (role == 'kolom' ? %w[size z center below] : %w[supports width depth tops])
      unknown = data.keys - allowed
      raise ArgumentError, "#{id}: field tidak dikenal #{unknown}" unless unknown.empty?
      %w[level ruang tipe source].each { |k| label(data.fetch(k), k) }
      @hosts.fetch(data.fetch('host'))
      @specs[id] = data.merge('role' => role)
    end

    def pair(value, name)
      raise ArgumentError, "#{name}: perlu dua angka" unless value.is_a?(Array) && value.size == 2
      value.map { |v| number(v, name) }
    end

    def axis(deg)
      a = number(deg, 'angle') * Math::PI / 180
      [Math.cos(a), Math.sin(a)]
    end

    def left(u)
      [-u[1], u[0]]
    end

    def move(p, u, d)
      [p[0] + d*u[0], p[1] + d*u[1]]
    end

    def body(id, xy, low, high, gap = 0)
      raise ArgumentError, "#{id}: rentang Z atau jarak bebas salah" unless high - low > EPS && gap >= 0
      axes = xy.each_index.map do |i|
        edge = subtract(xy[(i+1) % xy.size], xy[i])
        len = positive(Math.hypot(*edge), id)
        left(edge).map { |v| v / len }
      end
      Body.new(id, xy, low, high, gap, axes)
    end

    def regions(key)
      rows = @plan.fetch(key)
      raise ArgumentError, "#{key} harus daftar" unless rows.is_a?(Array)
      rows.each_with_object({}) do |r, out|
        id = label(r.fetch('id'), key)
        raise ArgumentError, "zona duplikat #{id}" if out.key?(id)
        raise ArgumentError, "#{id}: field zona salah" unless (r.keys - %w[id xy z gap]).empty?
        xy = r.fetch('xy').map { |p| pair(p, id) }
        raise ArgumentError, "#{id}: profil kurang titik atau ganda" unless xy.uniq.size == xy.size && xy.size >= 3
        lo, hi = pair(r.fetch('z'), id)
        gap = number(r.fetch('gap', 0), id)
        # Require every non-edge vertex strictly on the same side of every edge.
        2.times do
          a = body(id, xy, lo, hi, gap)
          if a.axes.each_with_index.all? { |u,i| xy.each_index.all? { |j|
               j == i || j == (i+1) % xy.size || dot(subtract(xy[j], xy[i]), u) > TINY
             } }
            out[id] = a
            break
          end
          xy = xy.reverse
        end
        raise ArgumentError, "#{id}: pecah profil cekung, bersilang atau segaris" unless out[id]
      end
    end

    def rect(center, u, a, b)
      [[-1,-1],[1,-1],[1,1],[-1,1]].map { |i,j| move(move(center,u,i*a/2),left(u),j*b/2) }
    end

    def bounds(a, u)
      a.xy.map { |p| dot(p, u) }.minmax
    end

    def planes(host)
      host.axes.each_with_index.map { |u,i| [u, dot(host.xy[i],u) + host.gap] }
    end

    def overlaps_z?(a, b)
      a.high > b.low - b.gap + TINY && a.low < b.high + b.gap - TINY
    end

    # Separating axes of both footprints. Touch is allowed at exactly the specified gap.
    def clash?(a, b)
      overlaps_z?(a,b) && (a.axes + b.axes).all? do |u|
        x,y = bounds(a,u)
        l,h = bounds(b,u)
        y > l - b.gap + TINY && x < h + b.gap - TINY
      end
    end

    def reject(id, message)
      @reasons["#{id}: #{message}"] += 1
      nil
    end

    # Every linear separation changes only at a projected edge. Include these events
    # as well as the requested axis and both ends of the travel interval.
    def shifts(a, dir, range, host, neighbours)
      lo, hi = range
      return [] if lo > hi + TINY
      return [lo] if (hi-lo).abs <= TINY
      vs = [lo,hi,0.0]
      planes(host).each do |u,edge|
        speed = dot(dir,u)
        vs << (edge - bounds(a,u).first) / speed if speed.abs > TINY
      end
      neighbours.each do |b|
        next unless overlaps_z?(a,b)
        (a.axes + b.axes).each do |u|
          speed = dot(dir,u)
          next if speed.abs <= TINY
          x,y = bounds(a,u)
          l,h = bounds(b,u)
          vs << (l - b.gap - y)/speed << (h + b.gap - x)/speed
        end
      end
      vs.select { |v| v >= lo-TINY && v <= hi+TINY }.uniq { |v| v.round(7) }.sort_by { |v| [v.abs,v] }
    end

    def candidates(s, a, center, dir, range, details)
      host = @hosts.fetch(s['host'])
      # Cull in Z and against the full swept footprint before the exact test.
      sweep = a.xy + a.xy.map { |p| move(p,dir,range[0]) } + a.xy.map { |p| move(p,dir,range[1]) }
      sx, sy = sweep.transpose.map(&:minmax)
      nearby = (@avoid + @placed.values.map(&:body)).select do |o|
        next true if o.gap > 0
        ox, oy = o.xy.transpose.map(&:minmax)
        ox[1] >= sx[0] && ox[0] <= sx[1] && oy[1] >= sy[0] && oy[0] <= sy[1]
      end
      others = nearby.select { |o| overlaps_z?(a,o) }
      if a.low < host.low + host.gap - TINY || a.high > host.high - host.gap + TINY
        return reject(a.id, "Z di luar #{host.id}")
      end
      offsets = shifts(a,dir,range,host,others)
      # All floors on this stack translate together. Include upper window edges
      # even when the original position clears every opening at ground level.
      upper = @above[a.id]
      while upper && range[0] < range[1]
        section = column_body(upper,center)
        offsets.concat(shifts(section,dir,range,@hosts.fetch(upper['host']),@avoid + @placed.values.map(&:body)))
        upper = @above[upper['id']]
      end
      offsets.uniq { |v| v.round(7) }.sort_by { |v| [v.abs,v] }.each do |d|
        @budget -= 1
        raise ArgumentError, "Batas pencarian tercapai, bagi per zona. #{summary_errors}" if @budget < 0
        b = body(a.id, a.xy.map { |p| move(p,dir,d) }, a.low, a.high)
        if planes(host).any? { |u,edge| bounds(b,u).first < edge - TINY }
          reject(a.id, "keluar #{host.id}")
          next
        end
        hits = others.select { |o| clash?(b,o) }
        hits.each { |o| reject(a.id, "bentrok #{o.id}") }
        next unless hits.empty?
        yield Choice.new(b, move(center,dir,d), details.merge('shift_mm'=>d))
      end
    end

    def column_body(s,center)
      id = s['id']
      w,h = pair(s.fetch('size'),id).map { |x| positive(x,id) }
      lo,hi = pair(s.fetch('z'),id)
      dir = axis(s.fetch('angle',0))
      body(id,rect(center,dir,w,h),lo,hi)
    end

    def column(s, &block)
      id = s['id']
      dir = axis(s.fetch('angle',0))
      if s['below']
        raise ArgumentError, "#{id}: kolom menerus mengikuti as bawah" if s.key?('center') || s.key?('slide')
        below = @placed.fetch(s['below'])
        center = below.center
      else
        center = pair(s.fetch('center'),id)
      end
      a = column_body(s,center)
      return reject(id,'elevasi kolom putus') if below && (below.body.high-a.low).abs > TINY
      candidates(s,a,center,dir,slide(s),{'below'=>s['below']},&block)
    end

    def slide(s)
      lo,hi = pair(s.fetch('slide',[0,0]), 'slide')
      raise ArgumentError, "#{s['id']}: slide terbalik" if lo > hi
      [lo,hi]
    end

    def beam(s, &block)
      id = s['id']
      u = axis(s.fetch('angle',0))
      v = left(u)
      w = positive(s.fetch('width'),id)
      depth = positive(s.fetch('depth'),id)
      supports = s['supports'].map { |k| @placed.fetch(k).body }.sort_by { |a| bounds(a,u).first }
      unless supports.all? { |a| a.axes.all? { |n| [dot(n,u).abs,dot(n,v).abs].min < 1e-10 } }
        return reject(id,'muka tumpuan tidak sejajar, perlu detail sambungan')
      end
      start = bounds(supports.first,u).last
      finish = bounds(supports.last,u).first
      return reject(id,'bentang bersih habis') if finish-start <= EPS
      sides = supports.map { |a| bounds(a,v) }
      base = sides.flatten.sum / 4.0
      lo,hi = slide(s)
      lo = [lo,sides.map(&:first).max + w/2 - base].max
      hi = [hi,sides.map(&:last).min - w/2 - base].min
      return reject(id,'lebar balok tidak tertampung kedua muka kolom') if lo > hi + TINY
      center = move(move([0,0],u,(start+finish)/2),v,base)
      tops = s.fetch('tops')
      raise ArgumentError, "#{id}: isi pilihan elevasi atas" unless tops.is_a?(Array) && !tops.empty?
      tops.each do |z|
        z = number(z,id)
        unless supports.all? { |a| z <= a.high + TINY && z-depth >= a.low-TINY }
          reject(id,'tinggi muka balok tidak bertemu penuh dengan kolom')
          next
        end
        a = body(id,rect(center,u,finish-start,w),z-depth,z)
        candidates(s,a,center,v,[lo,hi],{'supports'=>s['supports'],'clear_mm'=>finish-start},&block)
      end
    end

    def search(index)
      return true if index == @order.size
      id = @order[index]
      s = @specs[id]
      choose = s['role'] == 'kolom' ? :column : :beam
      public_send(choose, s) do |choice|
        @placed[id] = choice
        return true if search(index+1)
        @placed.delete(id)
      end
      false
    end

    def summary_errors
      @reasons.keys.last(12).join(' | ')
    end

    def solve
      raise ArgumentError, "Tidak ada kandidat lolos. #{summary_errors}" unless search(0)
      @placed.map do |id,c|
        s = @specs[id]
        a = c.body
        os = s.select { |k,_| %w[tipe kode level ruang].include?(k) }
        os['kode'] = id unless os.key?('kode')
        os['disiplin'] = 'STR'
        os['fase'] = 'baru'
        {
          'id'=>id, 'system'=>"#{s['level']} · #{s['role']}", 'kind'=>s['role'],
          'basis'=>s.fetch('basis','skematik'), 'qto'=>'kandidat', 'source'=>s['source'],
          'shape'=>'prism', 'loop'=>a.xy.map { |p| p + [a.low] }, 'offset'=>[0,0,a.high-a.low],
          'os'=>os, 'placement'=>c.details.merge('center'=>c.center,'z'=>[a.low,a.high],
            'host'=>s['host'],'angle'=>s.fetch('angle',0))
        }
      end
    end
  end
end
