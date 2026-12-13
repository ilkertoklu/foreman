module Agent::Face::Drawing
  WIDTH, WIDE, HEIGHT = 16, 24, 16

  BOX = { top: 2, bottom: 13, left: 1, right: 14 }.freeze

  def self.pair(rows, left, right)
    rows.map { |row| (("." * left) + row + ("." * (right - left - row.length)) + row).ljust(WIDTH, ".") }
  end

  EYES = {
    open: [ 5, pair(%w[ ## ## ## ## ], 4, 10) ],
    asleep: [ 8, pair(%w[ #### ], 3, 9) ],
    bright: [ 4, pair(%w[ ##. ### ### ### ### ], 3, 10) ],
    asking: [ 4, [ "...###..........", "...###..........", "...###..........", "...###....###...", "...###....###..." ] ],
    up: [ 3, pair(%w[ ## ## ## ], 4, 10) ],
    up_left: [ 3, pair(%w[ ## ## ## ], 2, 8) ],
    up_right: [ 3, pair(%w[ ## ## ## ], 6, 12) ],
    write: [ 9, pair(%w[ ### ### ], 6, 10) ],
    write_left: [ 9, pair(%w[ ### ### ], 5, 9) ],
    write_right: [ 9, pair(%w[ ### ### ], 7, 11) ],
    read: [ 8, pair(%w[ ### ### ### ], 4, 10) ],
    read_left: [ 8, pair(%w[ ### ### ### ], 3, 9) ],
    read_right: [ 8, pair(%w[ ### ### ### ], 5, 11) ],
    peer: [ 6, pair(%w[ ### ### ### ], 4, 9) ],
    peer_left: [ 6, pair(%w[ ### ### ### ], 2, 6) ],
    peer_right: [ 6, pair(%w[ ### ### ### ], 7, 11) ],
    arch: [ 5, pair(%w[ .###. ##.## #...# ], 2, 9) ],
    cross: [ 5, pair(%w[ #..# .##. .##. #..# ], 3, 9) ]
  }.freeze

  def self.question(drop)
    [ 18, 3 + drop, [
      ".###.",
      "##.##",
      "...##",
      "..##.",
      ".##..",
      ".....",
      ".##.."
    ] ]
  end

  TICK = [ 17, 2, [
    "......#",
    ".....##",
    "#...##.",
    "##.##..",
    ".###...",
    "..#...."
  ] ].freeze

  CROSS = [ 17, 2, [
    "##...##",
    ".##.##.",
    "..###..",
    "..###..",
    ".##.##.",
    "##...##"
  ] ].freeze

  def self.dossier(lines)
    [ 17, 4, [
      "###....",
      "#######",
      "#.....#",
      *Array.new(3) { |i| [ i < lines ? (i.odd? ? "#.##..#" : "#.###.#") : "#.....#", "#.....#" ] }.flatten,
      "#######"
    ] ]
  end

  def self.magnifier(along, down)
    [ 17, 3 + down, [ ".###..", "#...#.", "#...#.", "#...#.", ".###..", "....#.", ".....#" ].map { (("." * along) + it).ljust(7, ".") } ]
  end

  def self.pencil(along, lift, line)
    nib = [ "...##", "..###", ".###.", "#.#..", "##..." ].map { (("." * along) + it).ljust(7, ".") }
    [ 17, 9 - lift, [ *nib, *Array.new(lift, "......."), ".......", ("#" * line).ljust(7, ".") ] ]
  end

  def self.bubbles(count)
    [ 17, 1, [
      count > 2 ? "...###." : ".......",
      count > 2 ? "...###." : ".......",
      count > 2 ? "...###." : ".......",
      ".......",
      count > 1 ? ".##...." : ".......",
      count > 1 ? ".##...." : ".......",
      ".......",
      "#......"
    ] ]
  end

  def self.snooze(drift)
    [ 17, 1 - drift, [
      "..#####",
      ".....#.",
      "....#..",
      "...#...",
      "..#####",
      ".......",
      "####...",
      "..#....",
      ".#.....",
      "####..."
    ] ]
  end

  FRAMES = {
    calm: [ {} ],
    peeking: [ { eyes: :bright } ],
    pondering: [
      { eyes: :up_right, prop: bubbles(3) }, { eyes: :up_right, prop: bubbles(1) }, { eyes: :up, prop: bubbles(2) },
      { eyes: :up_left, prop: bubbles(3) }, { eyes: :up_left, prop: bubbles(1) }, { eyes: :up, prop: bubbles(2) }
    ],
    reading: [ { eyes: :read_left, prop: dossier(2) }, { eyes: :read, prop: dossier(3) }, { eyes: :read_right, prop: dossier(1) } ],
    searching: [
      { eyes: :peer_right, prop: magnifier(1, 0) }, { eyes: :peer, prop: magnifier(1, 1) },
      { eyes: :peer_left, prop: magnifier(0, 0) }, { eyes: :peer, prop: magnifier(0, 1) }
    ],
    typing: [
      { eyes: :write_right, prop: pencil(1, 0, 2) }, { hop: -1, eyes: :write, prop: pencil(2, 0, 4) },
      { eyes: :write_right, prop: pencil(2, 1, 6) }, { hop: -1, eyes: :write_left, prop: pencil(0, 0, 0) }
    ],
    expecting: [ { eyes: :asking, prop: question(0) }, { hop: 1, eyes: :asking, prop: question(1) } ],
    done: [ { hop: 1, eyes: :arch, prop: TICK } ],
    failed: [ { hop: -1, eyes: :cross, prop: CROSS } ],
    paused: [ { hop: -2, eyes: :asleep, prop: snooze(0) }, { hop: -2, eyes: :asleep, prop: snooze(1) } ]
  }.freeze

  class << self
    def sprite
      symbols = FRAMES.flat_map do |state, frames|
        frames.each_with_index.flat_map do |frame, index|
          [ symbol("#{state}-#{index + 1}", frame, wide: false), (symbol("#{state}-#{index + 1}-wide", frame, wide: true) if frame[:prop]) ]
        end
      end
      %(<svg xmlns="http://www.w3.org/2000/svg">#{symbols.compact.join}</svg>\n)
    end

    def grid(frame, wide:)
      cells = Array.new(HEIGHT) { Array.new(wide ? WIDE : WIDTH, false) }
      hop = frame.fetch(:hop, 0)
      eyes_top, eyes = EYES.fetch(frame.fetch(:eyes, :open))

      (BOX[:top]..BOX[:bottom]).each do |y|
        (BOX[:left]..BOX[:right]).each { |x| cells[y - hop][x] = true unless [ BOX[:top], BOX[:bottom] ].include?(y) && [ BOX[:left], BOX[:right] ].include?(x) }
      end
      each_cell(eyes, 0, eyes_top - hop) { |x, y| cells[y][x] = false }
      each_cell(frame[:prop][2], frame[:prop][0], frame[:prop][1]) { |x, y| cells[y][x] = true } if wide && frame[:prop]
      cells
    end

    private
      def symbol(id, frame, wide:)
        cells = grid(frame, wide: wide)
        %(<symbol id="#{id}" viewBox="0 0 #{cells.first.size} #{HEIGHT}"><path d="#{path(cells)}"/></symbol>)
      end

      def each_cell(rows, left, top)
        rows.each_with_index do |row, j|
          row.each_char.with_index do |cell, i|
            y, x = top + j, left + i
            yield x, y if cell == "#" && y.between?(0, HEIGHT - 1) && x.between?(0, WIDE - 1)
          end
        end
      end

      def path(cells)
        cells.each_with_index.map do |row, y|
          runs, x = +"", 0
          while x < row.size
            if row[x]
              stop = x
              stop += 1 while stop < row.size && row[stop]
              runs << "M#{x} #{y}h#{stop - x}v1h#{x - stop}z"
              x = stop
            else
              x += 1
            end
          end
          runs
        end.join
      end
  end
end
