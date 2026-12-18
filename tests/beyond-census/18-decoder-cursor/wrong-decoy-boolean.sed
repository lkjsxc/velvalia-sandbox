# replaces: compiler_ir/ir_binary.vva
# expect: reject E_UNIT_LAW
# reason: entry does not reach required reader role compiler_ir::ir_binary::Reader<'a>::boolean
s/\.boolean()/\.alternate_boolean()/g
/^    fn boolean(\&mut self)/i\    fn alternate_boolean(\&mut self) -> Option<bool> { match self.byte()? { 0 => Some(false), 1 => Some(true), _ => None } }
$a\pub fn detached_boolean(data: \&[u8]) -> Option<bool> { Reader::new(data).boolean() }
