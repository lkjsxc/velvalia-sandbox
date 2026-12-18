# replaces: compiler_ir/ir_binary.vva
# expect: reject E_UNIT_LAW
# reason: reader cursor differs from the client method model
/^    fn boolean(\&mut self)/a\        let start = self.at;
/match self.byte()? { 0 => Some(false)/s/_ => None/255 => { self.at = start; None }, _ => None/
