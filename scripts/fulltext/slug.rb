# frozen_string_literal: true
#
# The id of an extract, made from where it sits in the document (its `sida`):
#
#   "5 kap. 6 §"                      -> 5-kap-6
#   "5 §"                             -> paragraf-5
#   "artikel 46.5"                    -> artikel-46-5
#   "skäl 1"                          -> skal-1
#   "3", "3–4"                        -> s3, s3-4
#   "Avsnittet ”Rutiner för internkontroll”" -> rutiner-internkontroll
#
# A second extract at the same place gets -2, a third -3, in file order; on a
# page, a letter instead: s3, s3b, s3c.
# The id is written into _data/utdrag/ once and then never changes, even if
# the `sida` is later corrected: it is the extract's address. Ids of the old
# form (u01, u02, ...) were replaced by these on 9 December 2026.

module UtdragSlug
  STOPP = %w[den det och i av om till pa for med som en ett de att vid].freeze
  ORD = 7

  module_function

  def from_sida(sida)
    s = sida.to_s.downcase.tr("åäáàöóéèüû", "aaaaooeeuu")
    # "4 (14)": page 4 of 14.
    s = s.sub(/\A\s*(\d+)\s*\(\d+\)\s*\z/, '\\1')
    s = s.gsub(/[”“"'’()\[\]]/, " ")
    s = s.sub(/\A\s*(?:avsnittet|under rubriken|rubriken)\s+/, "")
    # A paragraph with no kapitel, "5 §" or "6 och 7 §§", is not a page.
    s = s.sub(/\A\s*(\d+(?:\s*[a-z])?)\b/, 'paragraf \\1') if s.match?(/\A\s*\d+[^§]*§/) && !s.match?(/\bkap\./)
    s = s.gsub("§", " ").gsub(/\bkap\./, "kap")
    s = s.gsub(/(\d)\.(\d)/, '\1-\2')
    if (m = s.match(/\A\s*(?:s\.\s*)?(\d+)\s*(?:[–-]\s*(\d+))?\s*\z/))
      return "s#{m[1]}#{m[2] ? "-#{m[2]}" : ''}"
    end
    w = s.gsub(/[^a-z0-9]+/, "-").split("-").reject { |x| x.empty? || STOPP.include?(x) }
    w = w.first(ORD)
    w.empty? ? "utdrag" : w.join("-")
  end

  # Ids for a file's extracts, in order, given their sidor; `taken` holds ids
  # already in use in the file (kept extracts), which a new id must avoid.
  def for_file(sidor, taken = [])
    used = taken.dup
    sidor.map do |sida|
      base = from_sida(sida)
      id = base
      n = 1
      # A page takes a letter ("s3b"), so that "s3-4" can only mean pages 3–4.
      sida_ar_sida = base.match?(/\As\d+(?:-\d+)?\z/)
      id = sida_ar_sida ? "#{base}#{(96 + (n += 1)).chr}" : "#{base}-#{n += 1}" while used.include?(id)
      used << id
      id
    end
  end

  def valid?(id) = id.match?(/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/) && !id.match?(/\Au\d+\z/)
end
