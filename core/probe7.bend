import Base

type Reply is Data:
  R{status: U32, ctype: String, body: String}

def head_text(+r: Reply, extra: String) -> String:
  match r:
    case R{status, ctype, body}:
      U32.show(status) ++ "|" ++ ctype ++ "|" ++ extra

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(head_text(R{200, "text/plain", "hi"}, "x"))
