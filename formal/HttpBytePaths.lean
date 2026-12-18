namespace Vva.HttpRejection.Framing

/-- Values in one iteration of either byte splitter. A range retains its
    source view. All symbolic roots refer to the current activation. -/
inductive Value where
  | bytes | peer | parameter | index | unit
  | whitespace (byte : Value)
  | lit (n : Nat)
  | len (view : Value)
  | byte (view offset : Value)
  | range (view lo hi : Value)
  | neg (v : Value)
  | binary (op : String) (a b : Value)
  | pair (a b : Value) | triple (a b c : Value)
  | variant (tag : Nat) (v : Value)
  deriving Repr, DecidableEq

inductive Path where
  | test (condition : Value) (yes no : Path)
  | requireValue (v : Value) (rest : Path)
  | again (nextIndex : Value)
  | returned (result : Value)
  deriving Repr, DecidableEq

def size : Value := .len .bytes
def here : Value := .byte .bytes .index
def succ (i : Value) : Value := .binary "\"+\"" i (.lit 1)
def exhausted : Value := .neg (.binary "\"<\"" .index size)
def prefixView : Value := .range .bytes (.lit 0) .index
def suffixView (i : Value) : Value := .range .bytes i size

def delimiterPath : Path :=
  let i := succ .index
  let empty := Value.range .bytes (.lit 0) (.lit 0)
  let found := Path.returned (.triple prefixView (suffixView i) (.lit 1))
  .test exhausted (.requireValue empty (.returned (.triple .bytes empty (.lit 0))))
    (.requireValue here (.requireValue i (.test (.binary "\"==\"" here .parameter)
      (.test (.binary "\"<=\"" i size)
        (.requireValue prefixView (.requireValue (suffixView i) found)) (.again i)) (.again i))))

def crlfPath : Path :=
  let i := succ .index
  let j := succ i
  let second := Value.byte .bytes i
  let err := Path.returned (.variant 1 (.lit 400))
  let ok := Path.returned (.variant 0 (.pair prefixView (suffixView j)))
  let both := Path.test (.binary "\">\"" j size) err
    (.requireValue prefixView (.requireValue (suffixView j) ok))
  let cr := Path.test (.binary "\">=\"" i size) err
    (.requireValue second (.test (.binary "\"!=\"" second (.lit 10)) err (.requireValue j both)))
  .test exhausted err (.requireValue here (.test (.binary "\"==\"" here (.lit 10)) err
    (.requireValue i (.test (.binary "\"==\"" here (.lit 13)) cr (.again i)))))

/-- The scan starts at the original second argument. On a comma, field
    zero preserves its source storage and field one is the successor of the
    scanned index. At exhaustion the flag is false and the index is unchanged. -/
def commaPath : Path :=
  let between := fun lo hi => Value.range .bytes lo hi
  let result := fun lo hi next flag =>
    let field := between lo hi
    Path.requireValue field (.returned (.triple field next (.lit flag)))
  let advance := Path.again (succ .index)
  let found := result .parameter .index (succ .index) 1
  let last := result .parameter size .parameter 0
  let empty := result (.lit 0) (.lit 0) .parameter 0
  .test exhausted (.test (.binary "\"<=\"" .parameter size) last empty)
    (.requireValue (succ .index) (.requireValue here
      (.test (.binary "\"==\"" here (.lit 44))
        (.test (.binary "\"<=\"" .parameter .index) found advance) advance)))

def wsPath : Path :=
  .test (.binary "\"==\"" .parameter (.lit 32)) (.returned (.lit 1))
    (.returned (.binary "\"==\"" .parameter (.lit 9)))

def trimLeftPath : Path :=
  let switch := Path.returned (.pair .index size)
  .test exhausted switch (.requireValue here
    (.test (.neg (.whitespace here)) switch (.requireValue (succ .index) (.again (succ .index)))))

def trimRightPath : Path :=
  let prev := Value.binary "\"-\"" .index (.lit 1)
  let byte := Value.byte .bytes prev
  let result := fun lo hi =>
    let slice := Value.range .bytes lo hi
    Path.requireValue slice (.returned slice)
  let empty := result (.lit 0) (.lit 0)
  let finish := Path.test (.binary "\">\"" .parameter .index) empty
    (.test (.binary "\">\"" .index size) empty (result .parameter .index))
  .test (.neg (.binary "\">\"" .index (.lit 0))) finish (.requireValue prev
    (.test (.binary "\"<\"" prev .parameter) finish
      (.test (.binary "\">=\"" prev size) finish
        (.requireValue byte (.test (.neg (.whitespace byte)) finish (.again prev))))))

def equalityEntryPath : Path :=
  .test (.binary "\"!=\"" size (.len .peer)) (.returned (.lit 0)) (.again (.lit 0))

def equalityLoopPath : Path :=
  let other := Value.byte .peer .index
  .test exhausted (.returned (.lit 1))
    (.requireValue here (.requireValue other
      (.test (.neg (.binary "\"==\"" here other)) (.returned (.lit 0))
        (.requireValue (succ .index) (.again (succ .index))))))

end Vva.HttpRejection.Framing
