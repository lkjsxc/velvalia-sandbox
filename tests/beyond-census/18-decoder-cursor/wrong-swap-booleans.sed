# replaces: compiler_ir/ir_binary.vva
# expect: reject E_UNIT_LAW
# reason: reader payload differs from the client method model
/match self.byte()? { 0 => Some(false)/s/0 => Some(false), 1 => Some(true)/0 => Some(true), 1 => Some(false)/
