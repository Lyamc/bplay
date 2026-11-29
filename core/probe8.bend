import Base

def greet(name: String) -> IO(String):
  do IO<String>:
    IO.sleep(1000)
    return "Hello, " ++ name

def h() -> IO(Unit):
  do IO<Unit>:
    text : String <- greet("world")
    IO.print(text)

def main() -> IO(Unit):
  h()