# replaces: compiler_ir/ir_binary.vva
# expect: reject E_UNIT_LAW
# reason: reader cursor differs from the client method model
/self.at = next;/s/next;/next; if self.at < self.data.len() { self.at += 1; }/
