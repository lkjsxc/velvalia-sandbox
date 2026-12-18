# Quote formal/sem-byte/fixtures/captures.txt into a Lean module (trusted
# quotation I/O). Usage:
#   awk -f quote-captures.awk IRSHA_FILE PACKET_DIR_FILE CENSUS_FILE captures.txt > Module.lean
# IRSHA_FILE holds the 64-hex-digit IR digest; PACKET_DIR_FILE holds the packet
# directory path; CENSUS_FILE is the reviewed census (formal/sem-byte/census.txt).
# All three are read with getline so no escape processing applies.
#
# The census fixes the exact instance set: every census label has exactly one
# capture and one packet, nothing else is quoted, each capture's function field
# must equal its census ordinal, ordinals are pairwise distinct, and no two
# captures share function bytes. Expected selections take the census ordinal.
function fail(msg) { print "quote-captures: " msg > "/dev/stderr"; bad = 1; exit 2 }
function hexlist(h,    i, out) {
  if (h !~ /^[0-9a-f]*$/ || length(h) % 2 != 0) fail("bad hex")
  out = ""
  for (i = 1; i <= length(h); i += 2) out = out (i > 1 ? ", " : "") "0x" substr(h, i, 2)
  return "[" out "]"
}
function decimal(x) { if (x !~ /^(0|[1-9][0-9]*)$/) fail("bad decimal " x); return x }
BEGIN {
  if ((getline irsha < ARGV[1]) <= 0) fail("missing IR digest")
  if (irsha !~ /^[0-9a-f]+$/ || length(irsha) != 64) fail("bad IR digest")
  if ((getline pdir < ARGV[2]) <= 0) fail("missing packet directory")
  while ((r = (getline line < ARGV[3])) > 0) {
    if (line ~ /^#/ || line == "") continue
    nf = split(line, f, " ")
    if (nf != 4 || f[1] !~ /^[a-z][a-z0-9_]*$/ || f[4] !~ /^[a-z][a-z0-9_]*$/) fail("malformed census line: " line)
    if (f[1] in ordinal) fail("duplicate census label " f[1])
    decimal(f[2]); decimal(f[3])
    if (f[2] in label) fail("census ordinal " f[2] " selected by both " label[f[2]] " and " f[1])
    ordinal[f[1]] = f[2]; label[f[2]] = f[1]; ncensus++
  }
  if (r < 0) fail("cannot read census")
  if (ncensus == 0) fail("empty census")
  ARGV[1] = ""; ARGV[2] = ""; ARGV[3] = ""
  print "import SemByteBindings"
  print "import SemByteRows"
  print "set_option maxRecDepth 100000"
  print ""
  print "/-! Generated from formal/sem-byte/fixtures/captures.txt (UNTRUSTED local"
  print "captures of hand-authored fixtures). Do not edit. -/"
  print "namespace Vva.SemByte.Fixtures"
  print "open Vva.SemByte"
  print ""
  print "def irIdentity : List Nat := " hexlist(irsha)
  print ""
  state = "capture"
}
/^#/ { next }
/^$/ { next }
state == "capture" {
  if ($1 != "capture" || NF != 11) fail("expected capture record at line " NR)
  name = $2
  if (name !~ /^[a-z][a-z0-9_]*$/ || (name in seen)) fail("bad or duplicate name " name)
  if (!(name in ordinal)) fail("capture " name " is not in the census")
  seen[name] = 1
  if (decimal($3) != ordinal[name]) fail("capture " name " selects function " $3 ", census ordinal is " ordinal[name])
  fid = ordinal[name]; rxoff = decimal($4); rxva = decimal($5); rxlen = decimal($6)
  fnoff = decimal($7); fnlen = decimal($8); trap = decimal($9)
  imgsha = $10; fnsha = $11
  if (length(imgsha) != 64 || length(fnsha) != 64) fail("bad digest for " name)
  if (fnsha in bytesOf) fail("captures " bytesOf[fnsha] " and " name " have identical function bytes")
  bytesOf[fnsha] = name
  state = "bytes"; next
}
state == "bytes" {
  if ($1 != "bytes" || NF != 2) fail("expected bytes record at line " NR)
  if (length($2) != 2 * fnlen) fail("function length mismatch for " name)
  print "def " name "_quoted : QuotedArtifacts where"
  print "  irRows := SemByteRows.rows"
  print "  irIdentity := irIdentity"
  print "  imageIdentity := " hexlist(imgsha)
  print "  rxFileOffset := " rxoff
  print "  rxVirtualBase := " rxva
  print "  rxFileLength := " rxlen
  print "  functionFileOffset := " fnoff
  print "  functionBytes := " hexlist($2)
  print "  functionBytesIdentity := " hexlist(fnsha)
  print "  trapAnchor := " trap
  print ""
  print "def " name "_selection : Selection :="
  print "  ⟨irIdentity, " fid ", " hexlist(fnsha) ", .postSetupSysV, .checkedI64X86Frame, .returnedOrLocatedOverflow⟩"
  print ""
  pfile = pdir "/" name ".packet"
  packet = ""
  if ((getline packet < pfile) <= 0) fail("missing packet for " name)
  if (packet !~ /^[0-9A-Za-z_ ]+$/) fail("packet " name " has bytes outside the token alphabet")
  if ((getline extra < pfile) > 0) fail("packet " name " has more than one line")
  print "def " name "_packet : String := \"" packet "\""
  print ""
  close(pfile)
  count++
  state = "capture"; next
}
END {
  if (bad) exit 2
  if (state != "capture") fail("truncated capture file")
  if (count == 0) fail("no captures")
  for (k in ordinal) if (!(k in seen)) fail("census label " k " has no capture")
  print "end Vva.SemByte.Fixtures"
}
