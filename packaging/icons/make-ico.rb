# frozen_string_literal: true

# Packs pictures into a Windows icon; make-icons.sh runs it.
#
#   ruby make-ico.rb OUT.ico SIZE:DEPTH:FILE...
#
# DEPTH is 8 (256 colours, each pixel there or not) or 32 (with an alpha
# channel), from a FILE of raw RGBA pixels; or "png", which stores a PNG as it
# is, as Windows expects for 256 pixels. ImageMagick can't do this: it writes
# every picture with transparency as 32-bit, and any other with few colours as
# 8-bit, and Windows then picks the wrong one.

# The rows of the AND mask: 1 bit a pixel, set where the icon is see-through.
def mask(rows, size)
  stride = (size + 31) / 32 * 4
  rows.map { |row| [row.map { |pixel| pixel[3] < 128 ? "1" : "0" }.join].pack("B*").ljust(stride, "\0") }.join
end

def bitmap(size, depth, rgba)
  raise "expected #{size}x#{size} RGBA pixels" unless rgba.bytesize == size * size * 4

  # Bitmaps in icons are stored bottom up.
  rows = rgba.bytes.each_slice(4).each_slice(size).to_a.reverse
  palette = "".b
  if depth == 8
    colours = rows.flatten(1).select { |pixel| pixel[3] >= 128 }.map { |pixel| pixel.first(3) }.uniq
    raise "#{colours.size} colours; at most 255 fit" if colours.size > 255

    index = colours.each_with_index.to_h { |colour, i| [colour, i + 1] } # 0 is black, for what is see-through
    palette = [[0, 0, 0], *colours].map { |r, g, b| [b, g, r, 0].pack("C4") }.join.ljust(1024, "\0")
    stride = (size + 3) / 4 * 4
    pixels = rows.map { |row| row.map { |p| p[3] < 128 ? 0 : index.fetch(p.first(3)) }.pack("C*").ljust(stride, "\0") }.join
  else
    pixels = rows.flatten(1).map { |r, g, b, a| [b, g, r, a].pack("C4") }.join
  end
  # BITMAPINFOHEADER; its height counts the colours and the mask.
  header = [40, size, size * 2, 1, depth, 0, 0, 0, 0, 0, 0].pack("Vl<l<vvVVl<l<VV")
  header + palette + pixels + mask(rows, size)
end

out, *entries = ARGV
pictures = entries.map do |entry|
  size, depth, file = entry.split(":", 3)
  data = File.binread(file)
  size = size.to_i
  depth == "png" ? [size, 32, data] : [size, depth.to_i, bitmap(size, depth.to_i, data)]
end

offset = 6 + (16 * pictures.size)
directory = pictures.map do |size, depth, data|
  entry = [size % 256, size % 256, 0, 0, 1, depth, data.bytesize, offset].pack("CCCCvvVV")
  offset += data.bytesize
  entry
end
File.binwrite(out, [0, 1, pictures.size].pack("vvv") + directory.join + pictures.map(&:last).join)
