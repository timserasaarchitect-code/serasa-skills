# frozen_string_literal: true

module SerasaStrFast
  module OSBridge
    module_function

    def index(path)
      rows = JSON.parse(File.read(path))
      raise ArgumentError, 'Gunakan viewport/elemen.json dari paket.py' unless rows.is_a?(Array)
      rows.group_by { |r| r['k'] }
    end

    def unique(rows, code)
      found = rows.fetch(code, [])
      raise ArgumentError, "#{code}: ditemukan #{found.size} kali di viewport" unless found.size == 1
      found.first
    end

    def box(row)
      b = row.fetch('b')
      unless b.is_a?(Array) && b.size == 6 && b.all? { |v| v.is_a?(Numeric) && v.to_f.finite? } &&
             (0..2).all? { |i| b[i+3] > b[i] }
        raise ArgumentError, "#{row['k']}: bbox tidak lengkap atau tipis, ukur profil secara langsung"
      end
      b.map { |cm| cm * 10.0 }
    end

    # Conservative keep-outs only. Do not infer a wall core from a world bbox.
    def import(plan, origin, path)
      codes = plan.fetch('protect', [])
      raise ArgumentError, 'protect harus daftar kode unik' unless codes.is_a?(Array) && codes.uniq == codes
      classes = plan.fetch('protect_classes', [])
      raise ArgumentError, 'protect_classes harus daftar kelas' unless classes.is_a?(Array)
      classes.each { |c| SerasaStrFast.label(c, 'kelas') }
      return if codes.empty? && classes.empty?
      raise ArgumentError, 'proteksi OS memerlukan viewport/elemen.json' unless path
      rows = index(path)
      selected = rows.values.flatten.select { |r| classes.include?(r['c']) }
      raise ArgumentError, 'Objek terpilih belum berkode, beri kode atau ukur manual' if selected.any? { |r| r['k'].to_s.empty? }
      plan['classes_without_matches'] = classes - selected.map { |r| r['c'] }
      (codes | selected.map { |r| r['k'] }).sort.each do |code|
        SerasaStrFast.label(code, 'protect')
        x,y,z,r,t,h = SerasaStrFast.subtract(box(unique(rows,code)), origin * 2)
        plan.fetch('avoid') << {'id'=>"OS/#{code}", 'xy'=>[[x,y],[r,y],[r,t],[x,t]], 'z'=>[z,h]}
      end
    end

    def verify_sources(plan, origin, path)
      snapshot = plan.slice('protect','protect_classes').merge('avoid'=>[])
      import(snapshot, origin, path)
      expected = plan['avoid'].select { |r| r['id'].start_with?('OS/') }
      raise ArgumentError, 'Penghalang OS berubah, ukur ulang dan periksa posisi' unless snapshot['avoid'] == expected
    end

    def validate(data, used)
      os = data.fetch('os')
      %w[kode tipe level ruang].each { |k| SerasaStrFast.label(os.fetch(k), k) }
      code = os['kode']
      raise ArgumentError, "kode OS tidak boleh auto atau berjarak luar" if code == 'auto' || code.strip != code
      raise ArgumentError, "kode OS duplikat #{code}" if used[code]
      used[code] = true
      # Do not silently round dimensions to a different catalogue size.
      t = os['tipe']
      pattern = data['kind'] == 'kolom' ? /\AK-?\d/ : /\A(?:B|BL|RB)-?\d|\ASL-/
      raise ArgumentError, "#{code}: tipe #{t} tidak cocok dengan peran" unless pattern.match?(t)
      standard = /\A(?:K|B|BL|RB|SL)-(\d{2})(\d{2})\z/.match(t)
      return unless standard
      p = data['loop']
      edges = [0,1].map { |i| Math.hypot(*SerasaStrFast.subtract(p[i+1],p[i])[0,2]) }
      dims = data['kind'] == 'kolom' ? edges.sort : [edges[1],data['offset'][2]]
      expected = standard.captures.map { |s| s.to_i*10 }
      expected.sort! if data['kind'] == 'kolom'
      raise ArgumentError, "#{code}: ukuran tidak cocok tipe #{t}" if dims.zip(expected).any? { |a,b| (a-b).abs > 1e-6 }
    end

    def check_existing(entities, codes, skip = nil)
      entities.each do |e|
        next if e == skip
        code = e.get_attribute('serasa','kode')
        raise ArgumentError, "kode OS sudah ada di model: #{code}" if codes[code]
        if e.is_a?(Sketchup::Group)
          check_existing(e.entities,codes)
        elsif e.is_a?(Sketchup::ComponentInstance)
          check_existing(e.definition.entities,codes)
        end
      end
    end

    # Mirrors sidik_struktur in serasa-os/scripts/tahapan.py.
    def fingerprint(rows)
      rx = /^(K\d|K-|B\d|B-|BL-|RB-|SL-|PL-|TG-|PD-|BP)/
      input = rows.values.flatten.select { |e| rx.match?(e['t'].to_s) }.map do |e|
        [e['t'], (e['b'] || []).map { |v| v.round(half: :even) }]
      end.sort
      serial = input.map { |t,b| "[#{JSON.generate(t)}, [#{b.join(', ')}]]" }.join(', ')
      Digest::MD5.hexdigest("[#{serial}]")[0,12]
    end

    def audit_frame(parts, rows, path)
      frame = JSON.parse(File.read(path))
      raise ArgumentError, 'struktur.json tidak cocok dengan viewport' unless frame['sidik'] == fingerprint(rows)
      by_element = frame.fetch('batang').group_by { |m| m['e'] }
      joints = {}
      parts.each do |data,_|
        id = data['id']
        row = unique(rows,data['os']['kode'])
        bars = by_element.fetch(row.fetch('i'),[])
        role = row['t'].start_with?('SL-') ? 'sloof' : data['kind']
        raise ArgumentError, "#{id}: batang hilang atau peran salah" if bars.empty? || bars.any? { |b| b['g'] != role }
        # One physical beam may be split at column faces or intermediate stations.
        nodes = bars.flat_map { |b| [b.fetch('a'),b.fetch('b')] }.uniq
        raise ArgumentError, "#{id}: indeks simpul salah" unless nodes.all? { |n|
          n.is_a?(Integer) && n >= 0 && n < frame.fetch('simpul').size
        }
        seen = [nodes.first]
        loop do
          count = seen.size
          bars.each do |b|
            ends = [b['a'],b['b']]
            seen |= ends unless (ends & seen).empty?
          end
          break if seen.size == count
        end
        raise ArgumentError, "#{id}: batang terputus" unless seen.size == nodes.size
        joints[id] = nodes
      end
      parts.each do |data,_|
        p = data['placement']
        refs = p['supports'] || [p['below']].compact
        shared = refs.map { |ref| joints[data['id']] & joints.fetch(ref) }
        if shared.any?(&:empty?) || shared.flatten.uniq.size < refs.size
          raise ArgumentError, "#{data['id']}: sambungan rangka hilang"
        end
      end
      joints.size
    end

    def audit(parts, origin, path, frame = nil)
      rows = index(path)
      parts.each do |data, faces|
        os = data.fetch('os')
        code = os['kode']
        row = unique(rows,code)
        {'t'=>'tipe','lv'=>'level','r'=>'ruang','fase'=>'fase'}.each do |k,attr|
          raise ArgumentError, "#{code}: #{attr} berbeda" unless row[k] == os[attr]
        end
        # Core rounds world bounds to 0.1 cm.
        limits = faces.flatten(1).transpose.map(&:minmax).transpose.flatten
        expected = SerasaStrFast.add(limits, origin * 2)
        error = box(row).zip(expected).map { |x,y| (x-y).abs }.max
        raise ArgumentError, "#{code}: selisih bbox #{error.round(3)} mm" if error > 0.500001
        if (data['placement']['angle'] % 90).abs > 1e-9
          raise ArgumentError, "#{code}: rangka_beton mengasumsikan X/Y. Verifikasi rangka serong terpisah."
        end
      end
      audit_frame(parts, rows, frame) if frame
      parts.size
    end
  end
end
