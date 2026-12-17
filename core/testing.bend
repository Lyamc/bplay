# Shared assertion helpers for the runtime test modules. A mismatch exits the
# test process with a non-zero code through IO.die, so `build.ps1 -Check`
# actually fails instead of only printing a difference.
import Base

def eq_go(same: Bool, name: String, +got: String, +want: String) -> IO(Unit):
  match same:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, "FAIL " ++ name ++ " got=" ++ got ++ " want=" ++ want)

def eq(name: String, +got: String, +want: String) -> IO(Unit):
  eq_go(String.eq(got, want), name, got, want)

def true_go(ok: Bool, name: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, "FAIL " ++ name)

def true(name: String, ok: Bool) -> IO(Unit):
  true_go(ok, name)

def contains_go(hit: Bool, name: String, +text: String) -> IO(Unit):
  match hit:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, "FAIL " ++ name ++ " missing substring in " ++ text)

def contains(name: String, +text: String, +needle: String) -> IO(Unit):
  contains_go(String.contains(text, needle), name, text)
