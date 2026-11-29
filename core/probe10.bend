import Base

@unsafe def tw_go(~p: Char -> Bool, s: String, acc: List<&2, Char>) -> String:
  match s:
    case SNil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case SCon{h, t}:
      tw_if(~p, p(h), h, t, acc)

@unsafe def tw_if(~p: Char -> Bool, hit: Bool, h: Char, t: String, acc: List<&2, Char>) -> String:
  match hit:
    case True{}:
      tw_go(~p, t, h <> acc)
    case False{}:
      String.from_list(List.reverse(&2, Char, acc))

def main() -> IO(Unit):
  IO.print(tw_go(~(c => Bool.not(U32.is_eq(Char.to_u32(c), 32))), "abc def", Nil{}))