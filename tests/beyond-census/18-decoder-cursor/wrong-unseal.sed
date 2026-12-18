# replaces: compiler_ir/ir_binary.vva
# expect: reject E_UNIT_LAW
# reason: reader constructor is missing from the nominal seal
s/^sealed struct Reader</struct Reader</
