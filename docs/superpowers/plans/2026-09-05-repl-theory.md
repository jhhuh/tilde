# REPL as a Type — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Notes (six markdown chapters) backed by a small typechecked Haskell package showing what a monad needs to host an automatic REPL for an existing DSL, including a Quake-style console on a running program.

**Architecture:** Interfaces are GADTs `cmd r`; programs are a freer monad `Client cmd`; servers are ambient (`class Interp cmd m`); a running server is reached through a first-class, region-tagged `Endpoint s cmd n`. The REPL is one term `repl` over the capabilities R (`Read`, layered on `Raw` + `Parse`), P (`Print` + `Render`), S (an endpoint), with E (`Interp cmd m`) and `Try m` on the server side. The same `repl` runs as a pure session (`PureM`) and a terminal console (`IO`), and attaches to a running program via `withServer` + `Yield`.

**Tech Stack:** GHC 9.8.4 via nix flake, cabal, boot libraries only (`base`, `mtl`, `transformers`, `stm`, `containers`). No test framework — a tiny `check` helper and `exitFailure`.

Spec: `docs/superpowers/specs/2026-09-05-repl-theory-design.md`.

## Global Constraints

- Dependencies: only `base`, `mtl`, `transformers`, `stm`, `containers` (all ship with GHC).
- Language: `GHC2021` plus `default-extensions: GADTs, LambdaCase`; `UndecidableInstances` and `AllowAmbiguousTypes` only as per-module pragmas where a step says so.
- Every build/test command runs as `nix develop -c <cmd>` from the project root.
- Names diverge from the spec in three deliberate places (record them in the notes, not the spec): `Endpoint.submit :: forall r. cmd r -> n (Either Err r)` (rank-2, so `restrict` is trivial); `Print i cmd` has no `o` parameter (the output alphabet is chosen by a `Render o cmd` instance, avoiding ambiguous types); reader/parser constructors are `NoParse`/`QuitRead` and `QuitCmd` to avoid clashing with `Response`'s `Unparsed`/`Bye`.
- The GADT `Read` shadows `Prelude.Read`: modules that import `Repl.Read` unqualified also `import Prelude hiding (Read)`.
- Commit after every task; never leave the tree failing `cabal build`.

---

### Task 1: Scaffold + `Repl.Core`

**Files:**
- Create: `flake.nix`, `.envrc`, `.gitignore`, `repl-theory.cabal`, `artifacts/plan_repl-theory.md`
- Create: `src/Repl/Core.hs`
- Create: `test/Check.hs`, `test/CoreSpec.hs`, `test/Main.hs`

**Interfaces:**
- Produces (used by every later task): `Client(..)`, `send :: cmd r -> Client cmd r`, `class Monad m => Interp cmd m where interp :: cmd r -> m r`, `run :: Interp cmd m => Client cmd a -> m a`, `data (f :+: g) r = InL (f r) | InR (g r)`, `data Some cmd = forall r. Some (cmd r)`, `data Resp cmd = forall r. Resp (cmd r) r`, `type Err = String`, `class Monad m => Try m where try :: m a -> m (Either Err a)`, `serverExited :: Err`, `data Response i a = Answer a | Unparsed [i] | Failed Err | Bye` (Eq, Show, Functor), `newtype Endpoint s cmd n = Endpoint { submit :: forall r. cmd r -> n (Either Err r) }`, `local :: (Interp cmd m, Try m) => Endpoint s cmd m`, `restrict :: (forall r. c' r -> c r) -> Endpoint s c n -> Endpoint s c' n`.
- Produces (test): `check :: (Eq a, Show a) => String -> a -> a -> IO Bool`.

- [ ] **Step 1: Write the scaffolding files**

`flake.nix`:
```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in {
      devShells = forAll (pkgs: {
        default = pkgs.mkShell { packages = [ pkgs.ghc pkgs.cabal-install ]; };
      });
    };
}
```

`.envrc`:
```
use flake
```

`.gitignore`:
```
dist-newstyle/
result
.direnv/
```

`repl-theory.cabal`:
```cabal
cabal-version: 3.0
name:          repl-theory
version:       0.1.0.0
synopsis:      What a monad needs to host an automatic REPL — notes with typechecked code
build-type:    Simple

common shared
  default-language:   GHC2021
  default-extensions: GADTs LambdaCase
  ghc-options:        -Wall
  build-depends:      base >=4.18 && <5, mtl, transformers, stm, containers

library
  import:          shared
  hs-source-dirs:  src
  exposed-modules: Repl.Core

test-suite spec
  import:         shared
  type:           exitcode-stdio-1.0
  hs-source-dirs: test
  main-is:        Main.hs
  other-modules:  Check CoreSpec
  build-depends:  repl-theory
  ghc-options:    -threaded
```

`artifacts/plan_repl-theory.md`:
```markdown
# Plan pointer

Implementation plan: docs/superpowers/plans/2026-09-05-repl-theory.md
Design spec:         docs/superpowers/specs/2026-09-05-repl-theory-design.md
```

- [ ] **Step 2: Write the test harness and the failing Core test**

`test/Check.hs`:
```haskell
module Check (check, runTests) where

import Control.Monad (unless)
import System.Exit (exitFailure)

check :: (Eq a, Show a) => String -> a -> a -> IO Bool
check name expected actual
  | expected == actual = putStrLn ("ok   " ++ name) >> pure True
  | otherwise = do
      putStrLn ("FAIL " ++ name)
      putStrLn ("  expected: " ++ show expected)
      putStrLn ("  actual:   " ++ show actual)
      pure False

runTests :: [IO Bool] -> IO ()
runTests ts = do
  results <- sequence ts
  putStrLn (show (length (filter id results)) ++ "/" ++ show (length results) ++ " passed")
  unless (and results) exitFailure
```

`test/CoreSpec.hs`:
```haskell
module CoreSpec (tests) where

import Control.Monad.State
import Check
import Repl.Core

data Counter r where
  Inc :: Counter ()
  Get :: Counter Int

instance Interp Counter (State Int) where
  interp Inc = modify (+ 1)
  interp Get = get

data Log r where
  Note :: String -> Log ()

instance Interp Log (State Int) where
  interp (Note _) = pure ()

instance Try (State Int) where
  try = fmap Right

prog :: Client Counter Int
prog = send Inc >> send Inc >> send Get

mixed :: Client (Counter :+: Log) Int
mixed = send (InL Inc) >> send (InR (Note "hi")) >> send (InL Get)

tests :: [IO Bool]
tests =
  [ check "run folds a client into the ambient server" 2 (evalState (run prog) 0)
  , check "sum of interfaces interprets both summands" 1 (evalState (run mixed) 0)
  , check "local endpoint answers through try" (Right 3) (evalState (submit local Get) 3)
  , check "restrict routes a sub-vocabulary through inject" (Right 5)
      (evalState (submit (restrict (\Get' -> Get) local) Get') 5)
  , check "Response is a functor" (Answer 2 :: Response () Int) (fmap (+ 1) (Answer 1))
  ]

data Sub r where
  Get' :: Sub Int
```

`test/Main.hs`:
```haskell
module Main (main) where

import Check
import qualified CoreSpec

main :: IO ()
main = runTests (concat [CoreSpec.tests])
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `git add -A && nix develop -c cabal build spec 2>&1 | tail -5`
Expected: compile error, `Could not find module 'Repl.Core'` (the flake needs the files tracked by git, hence `git add` first).

- [ ] **Step 4: Write `src/Repl/Core.hs`**

```haskell
-- | The core vocabulary: interfaces, clients, ambient servers, endpoints.
module Repl.Core
  ( Client (..), send, Interp (..), run
  , (:+:) (..)
  , Some (..), Resp (..)
  , Err, Try (..), serverExited
  , Response (..)
  , Endpoint (..), local, restrict
  ) where

-- | A program over an interface: the freer monad. Every 'Step' is a yield point.
data Client cmd a where
  Pure :: a -> Client cmd a
  Step :: cmd r -> (r -> Client cmd a) -> Client cmd a

instance Functor (Client cmd) where
  fmap f (Pure a)   = Pure (f a)
  fmap f (Step c k) = Step c (fmap f . k)

instance Applicative (Client cmd) where
  pure = Pure
  mf <*> ma = mf >>= \f -> fmap f ma

instance Monad (Client cmd) where
  Pure a   >>= f = f a
  Step c k >>= f = Step c (\r -> k r >>= f)

send :: cmd r -> Client cmd r
send c = Step c Pure

-- | An ambient server: the monad we are in knows how to answer @cmd@.
class Monad m => Interp cmd m where
  interp :: cmd r -> m r

-- | Pairing a client with the ambient server is a fold.
run :: Interp cmd m => Client cmd a -> m a
run (Pure a)   = pure a
run (Step c k) = interp c >>= run . k

-- | Sum of interfaces (à la carte).
data (f :+: g) r = InL (f r) | InR (g r)
infixr 5 :+:

instance (Interp f m, Interp g m) => Interp (f :+: g) m where
  interp (InL f) = interp f
  interp (InR g) = interp g

-- | A command before it is answered: response type hidden.
data Some cmd = forall r. Some (cmd r)

-- | A command after it is answered: paired with its response.
data Resp cmd = forall r. Resp (cmd r) r

type Err = String

-- | Failure observable as a value (the L-side control constraint).
class Monad m => Try m where
  try :: m a -> m (Either Err a)

serverExited :: Err
serverExited = "server exited"

-- | What the frontend reports for one unit of input.
data Response i a
  = Answer a
  | Unparsed [i]
  | Failed Err
  | Bye
  deriving (Eq, Show, Functor)

-- | A handle to a running server of @cmd@, usable from @n@.
-- The phantom @s@ is a region tag bounding the endpoint's lifetime (spec §3.9).
newtype Endpoint s cmd n = Endpoint { submit :: forall r. cmd r -> n (Either Err r) }

-- | The frontend *is* the server: submit is just interp under try.
local :: (Interp cmd m, Try m) => Endpoint s cmd m
local = Endpoint (try . interp)

-- | Expose a sub-vocabulary through an existing endpoint.
restrict :: (forall r. c' r -> c r) -> Endpoint s c n -> Endpoint s c' n
restrict inj (Endpoint f) = Endpoint (f . inj)
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `git add -A && nix develop -c cabal test 2>&1 | tail -8`
Expected: five `ok` lines and `5/5 passed`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "Scaffold nix/cabal package; Repl.Core: Client, Interp, sums, Endpoint"
```

---

### Task 2: `Repl.Read` — Raw, Parse, and the generic multiline reader

**Files:**
- Create: `src/Repl/Read.hs`
- Create: `test/ReadSpec.hs`
- Modify: `repl-theory.cabal` (add `Repl.Read` to `exposed-modules`; `ReadSpec` to `other-modules`)
- Modify: `test/Main.hs`

**Interfaces:**
- Consumes: `Interp`, `Some` from Task 1.
- Produces: `data Raw i r where Raw :: PromptKind -> Raw i (Maybe i)`; `data PromptKind = Fresh | Continue`; `class Parse i cmd where parse :: [i] -> ParseResult cmd`; `data ParseResult cmd = Incomplete | Invalid | QuitCmd | Complete (Some cmd)`; `data Read i cmd r where Read :: Read i cmd (ReadResult i cmd)`; `data ReadResult i cmd = EOF | NoParse [i] | QuitRead | Parsed (Some cmd)`; the instance `(Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m`.

- [ ] **Step 1: Write the failing reader tests**

`test/ReadSpec.hs`:
```haskell
module ReadSpec (tests) where

import Control.Monad.State
import Data.List (isSuffixOf)
import Prelude hiding (Read)
import Check
import Repl.Core
import Repl.Read

-- A toy input source: a list of lines, recording which prompts were shown.
newtype Feed a = Feed (State ([String], [PromptKind]) a)
  deriving (Functor, Applicative, Monad)

instance Interp (Raw String) Feed where
  interp (Raw k) = Feed $ state $ \(ls, ps) -> case ls of
    []       -> (Nothing, (ls, ps ++ [k]))
    (x : xs) -> (Just x, (xs, ps ++ [k]))

data Toy r where
  Say :: String -> Toy ()

-- A line ending in a backslash continues on the next line.
instance Parse String Toy where
  parse ls
    | "\\" `isSuffixOf` last ls = Incomplete
    | otherwise = case words (concatMap strip ls) of
        ("say" : ws) -> Complete (Some (Say (unwords ws)))
        ["quit"]     -> QuitCmd
        _            -> Invalid
    where strip l = (if "\\" `isSuffixOf` l then init l else l) ++ " "

summary :: ReadResult String Toy -> String
summary EOF                    = "eof"
summary (NoParse ls)           = "noparse:" ++ show ls
summary QuitRead               = "quit"
summary (Parsed (Some (Say s))) = "say:" ++ s

readOnce :: [String] -> (String, [String], [PromptKind])
readOnce ls =
  let Feed m = interp (Read :: Read String Toy (ReadResult String Toy))
      (r, (rest, ps)) = runState m (ls, [])
  in (summary r, rest, ps)

tests :: [IO Bool]
tests =
  [ check "single line parses" ("say:hi", ["next"], [Fresh]) (readOnce ["say hi", "next"])
  , check "multiline accumulates with a continuation prompt"
      ("say:hi there", [], [Fresh, Continue]) (readOnce ["say \\", "hi there"])
  , check "invalid input is reported with the whole span"
      ("noparse:[\"bogus \\\\\",\"???\"]", [], [Fresh, Continue]) (readOnce ["bogus \\", "???"])
  , check "EOF mid-command reports the partial span"
      ("noparse:[\"say \\\\\"]", [], [Fresh, Continue]) (readOnce ["say \\"])
  , check "EOF on a fresh prompt is EOF" ("eof", [], [Fresh]) (readOnce [])
  , check "quit is a reader verdict" ("quit", [], [Fresh]) (readOnce ["quit"])
  ]
```

Wire it in: add `ReadSpec` to `other-modules` in the cabal file, and in `test/Main.hs` add `import qualified ReadSpec` and change the list to `concat [CoreSpec.tests, ReadSpec.tests]`.

- [ ] **Step 2: Run to verify failure**

Run: `nix develop -c cabal build spec 2>&1 | grep -m1 "Could not find module"`
Expected: `Could not find module 'Repl.Read'`.

- [ ] **Step 3: Write `src/Repl/Read.hs`** and add `Repl.Read` to `exposed-modules`

```haskell
-- | R: reading is layered. 'Raw' yields one chunk; 'Read' accumulates chunks until
-- the parser is satisfied. Multiline input lives entirely here.
module Repl.Read
  ( Raw (..), PromptKind (..)
  , Parse (..), ParseResult (..)
  , Read (..), ReadResult (..)
  ) where

import Prelude hiding (Read)
import Repl.Core

-- | The primitive: one chunk of input, shown with the given prompt. 'Nothing' is EOF.
data Raw i r where
  Raw :: PromptKind -> Raw i (Maybe i)

data PromptKind = Fresh | Continue
  deriving (Eq, Show)

-- | The parser's verdict on the chunks accumulated so far.
data ParseResult cmd = Incomplete | Invalid | QuitCmd | Complete (Some cmd)

class Parse i cmd where
  parse :: [i] -> ParseResult cmd

-- | R proper: obtain a command, or report why not.
data Read i cmd r where
  Read :: Read i cmd (ReadResult i cmd)

data ReadResult i cmd = EOF | NoParse [i] | QuitRead | Parsed (Some cmd)

-- | Provided once for every input type, vocabulary and monad.
-- The accumulation buffer is local to one 'Read'; the monad carries no reader state.
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m where
  interp Read = go []
    where
      go acc = do
        chunk <- interp (Raw (if null acc then Fresh else Continue))
        case chunk of
          Nothing -> pure (if null acc then EOF else NoParse acc)
          Just c ->
            let acc' = acc ++ [c]
            in case parse acc' of
                 Incomplete -> go acc'
                 Invalid    -> pure (NoParse acc')
                 QuitCmd    -> pure QuitRead
                 Complete s -> pure (Parsed s)
```

- [ ] **Step 4: Run tests**

Run: `nix develop -c cabal test 2>&1 | tail -3`
Expected: `11/11 passed`.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "Repl.Read: Raw, Parse, and the generic multiline Read instance"
```

---

### Task 3: `Repl.Print`, `Repl.Loop`, `Repl.Pure` — the loop and the pure harness

**Files:**
- Create: `src/Repl/Print.hs`, `src/Repl/Loop.hs`, `src/Repl/Pure.hs`
- Create: `test/LoopSpec.hs`
- Modify: `repl-theory.cabal`, `test/Main.hs`

**Interfaces:**
- Consumes: Tasks 1–2.
- Produces: `class Render o cmd where render :: Resp cmd -> o`; `data Print i cmd r where Print :: Response i (Resp cmd) -> Print i cmd ()`; `renderResponse :: Response String String -> String`; `repl :: forall i cmd n s. (Interp (Read i cmd) n, Interp (Print i cmd) n) => Endpoint s cmd n -> n ()` (call as `repl @String ep`); `data Sess i o st = Sess { inputs :: [i], outputs :: [Response i o], world :: st }`; `newtype PureM i o st a = PureM { unPure :: StateT (Sess i o st) (Either Err) a }`; `runPure :: st -> [i] -> PureM i o st a -> Either Err (a, Sess i o st)`; `runSession :: (Interp cmd (PureM i o st), Parse i cmd, Render o cmd) => Proxy cmd -> st -> [i] -> ([Response i o], st)`.

- [ ] **Step 1: Write the failing end-to-end test with a toy vocabulary**

`test/LoopSpec.hs`:
```haskell
module LoopSpec (tests) where

import Control.Monad.State
import Data.Proxy
import Check
import Repl.Core
import Repl.Read (Parse (..), ParseResult (..))
import Repl.Print
import Repl.Pure

data Counter r where
  Inc  :: Counter ()
  Get  :: Counter Int
  Boom :: Counter ()

instance Interp Counter (PureM i o Int) where
  interp Inc  = PureM (modify (\s -> s { world = world s + 1 }))
  interp Get  = PureM (gets world)
  interp Boom = PureM (modify (\s -> s { world = world s + 100 }) >> lift (Left "boom"))

instance Parse String Counter where
  parse ls = case unwords ls of
    "inc"  -> Complete (Some Inc)
    "get"  -> Complete (Some Get)
    "boom" -> Complete (Some Boom)
    ":q"   -> QuitCmd
    _      -> Invalid

instance Render String Counter where
  render (Resp Inc ())  = "ok"
  render (Resp Get n)   = show n
  render (Resp Boom ()) = "unreachable"

sess :: [String] -> ([Response String String], Int)
sess = runSession (Proxy :: Proxy Counter) 0

tests :: [IO Bool]
tests =
  [ check "a session is a pure function of its input"
      ([Answer "ok", Answer "ok", Answer "2", Bye], 2) (sess ["inc", "inc", "get", ":q"])
  , check "unparsable input is reported and the loop continues"
      ([Unparsed ["wat"], Answer "0", Bye], 0) (sess ["wat", "get", ":q"])
  , check "a failing command is reported, rolled back, and the loop continues"
      ([Failed "boom", Answer "0", Bye], 0) (sess ["boom", "get", ":q"])
  , check "EOF ends the session without Bye" ([Answer "0"], 0) (sess ["get"])
  , check "renderResponse formats every case"
      ["x", "?? a b", "error: e", "bye"]
      (map renderResponse [Answer "x", Unparsed ["a", "b"], Failed "e", Bye])
  ]
```

Wire in `LoopSpec` (cabal `other-modules`, `test/Main.hs` import and list).

- [ ] **Step 2: Verify failure**

Run: `nix develop -c cabal build spec 2>&1 | grep -m1 "Could not find module"`
Expected: `Could not find module 'Repl.Print'`.

- [ ] **Step 3: Write `src/Repl/Print.hs`**

```haskell
-- | P: emit what happened to one unit of input.
module Repl.Print (Print (..), Render (..), renderResponse) where

import Repl.Core

-- | Render a command's response into the output alphabet @o@.
-- The only place the existential response type inside 'Resp' is eliminated.
class Render o cmd where
  render :: Resp cmd -> o

data Print i cmd r where
  Print :: Response i (Resp cmd) -> Print i cmd ()

-- | Default textual layout of a whole 'Response', for String frontends.
renderResponse :: Response String String -> String
renderResponse (Answer o)    = o
renderResponse (Unparsed ls) = "?? " ++ unwords ls
renderResponse (Failed e)    = "error: " ++ e
renderResponse Bye           = "bye"
```

- [ ] **Step 4: Write `src/Repl/Loop.hs`**

```haskell
{-# LANGUAGE AllowAmbiguousTypes #-}
-- | L: the loop. The only REPL-specific term in the design.
module Repl.Loop (repl) where

import Prelude hiding (Read)
import Repl.Core
import Repl.Print
import Repl.Read

-- | Read, submit, print, repeat. @i@ is not fixed by the arguments; apply it
-- explicitly: @repl \@String ep@.
repl :: forall i cmd n s. (Interp (Read i cmd) n, Interp (Print i cmd) n)
     => Endpoint s cmd n -> n ()
repl ep = loop
  where
    out :: Response i (Resp cmd) -> n ()
    out = interp . Print

    loop :: n ()
    loop = do
      r <- interp (Read :: Read i cmd (ReadResult i cmd))
      case r of
        EOF             -> pure ()
        QuitRead        -> out Bye
        NoParse ls      -> out (Unparsed ls) >> loop
        Parsed (Some c) -> do
          res <- submit ep c
          out (either Failed (Answer . Resp c) res)
          loop
```

- [ ] **Step 5: Write `src/Repl/Pure.hs`**

```haskell
-- | The abstract REPL: frontend and server share one pure monad.
module Repl.Pure (PureM (..), Sess (..), runPure, runSession) where

import Control.Monad.State
import Data.Proxy
import Prelude hiding (Read)
import Repl.Core
import Repl.Loop
import Repl.Print
import Repl.Read

data Sess i o st = Sess { inputs :: [i], outputs :: [Response i o], world :: st }

-- | Failure sits at the bottom of the stack, so 'try' rolls state back.
newtype PureM i o st a = PureM { unPure :: StateT (Sess i o st) (Either Err) a }
  deriving (Functor, Applicative, Monad)

instance Interp (Raw i) (PureM i o st) where
  interp (Raw _) = PureM $ state $ \s -> case inputs s of
    []       -> (Nothing, s)
    (x : xs) -> (Just x, s { inputs = xs })

instance Render o cmd => Interp (Print i cmd) (PureM i o st) where
  interp (Print r) = PureM $ modify $ \s -> s { outputs = outputs s ++ [fmap render r] }

instance Try (PureM i o st) where
  try (PureM m) = PureM $ StateT $ \s -> Right $ case runStateT m s of
    Left e        -> (Left e, s)
    Right (a, s') -> (Right a, s')

runPure :: st -> [i] -> PureM i o st a -> Either Err (a, Sess i o st)
runPure st is (PureM m) = runStateT m (Sess is [] st)

-- | A whole REPL session as a pure function. The endpoint is 'local'.
runSession :: forall i o st cmd. (Interp cmd (PureM i o st), Parse i cmd, Render o cmd)
           => Proxy cmd -> st -> [i] -> ([Response i o], st)
runSession _ st is =
  case runPure st is (repl @i (local :: Endpoint () cmd (PureM i o st))) of
    Right ((), s) -> (outputs s, world s)
    Left e        -> error ("runSession: failure escaped try: " ++ e)
```

Add `Repl.Print Repl.Loop Repl.Pure` to `exposed-modules`.

- [ ] **Step 6: Run tests**

Run: `nix develop -c cabal test 2>&1 | tail -3`
Expected: `16/16 passed`.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "Repl.Print, Repl.Loop, Repl.Pure: the loop and a pure session harness"
```

---

### Task 4: `Repl.IO` — terminal instances, StateT lifting, Try for IO

**Files:**
- Create: `src/Repl/IO.hs`, `test/IOSpec.hs`
- Modify: `repl-theory.cabal`, `test/Main.hs`

**Interfaces:**
- Produces: instances `Interp (Raw String) IO`, `Render String cmd => Interp (Print String cmd) IO`, `Try IO`, `Interp (Raw i) m => Interp (Raw i) (StateT s m)`, `Interp (Print i cmd) m => Interp (Print i cmd) (StateT s m)`, `Try m => Try (StateT s m)` (rollback); `newtype DslError = DslError Err`; `throwErr :: MonadIO m => Err -> m a`.

- [ ] **Step 1: Write the failing tests**

`test/IOSpec.hs`:
```haskell
module IOSpec (tests) where

import Control.Monad.State
import Check
import Repl.Core
import Repl.IO

tests :: [IO Bool]
tests =
  [ do r <- try (throwErr "boom" :: IO Int)
       check "Try IO observes a DSL failure as a value" (Left "boom") r
  , do r <- try (pure 7 :: IO Int)
       check "Try IO passes success through" (Right 7) r
  , do r <- runStateT (try (modify (+ 1) >> throwErr "x" :: StateT Int IO ())) 0
       check "Try over StateT rolls state back on failure" (Left "x", 0) r
  , do r <- runStateT (try (modify (+ 1) :: StateT Int IO ())) 0
       check "Try over StateT keeps state on success" (Right (), 1) r
  ]
```

Wire in `IOSpec`.

- [ ] **Step 2: Verify failure**

Run: `nix develop -c cabal build spec 2>&1 | grep -m1 "Could not find module"`
Expected: `Could not find module 'Repl.IO'`.

- [ ] **Step 3: Write `src/Repl/IO.hs`** and add to `exposed-modules`

```haskell
-- | The real frontend: stdin/stdout instances, plus lifting through StateT
-- so a standalone REPL can run in the server's own stack.
module Repl.IO (DslError (..), throwErr) where

import qualified Control.Exception as E
import Control.Monad.State
import Prelude hiding (Read)
import System.IO
import Repl.Core
import Repl.Print
import Repl.Read

instance Interp (Raw String) IO where
  interp (Raw k) = do
    putStr (case k of Fresh -> "> "; Continue -> "... ")
    hFlush stdout
    eof <- isEOF
    if eof then pure Nothing else Just <$> getLine

instance Render String cmd => Interp (Print String cmd) IO where
  interp (Print r) = putStrLn (renderResponse (fmap render r))

-- | How a DSL interpreter running over IO signals failure.
newtype DslError = DslError Err
  deriving Show

instance E.Exception DslError where
  displayException (DslError e) = e

throwErr :: MonadIO m => Err -> m a
throwErr = liftIO . E.throwIO . DslError

instance Try IO where
  try m = either (Left . E.displayException) Right <$> E.try @E.SomeException m

instance Interp (Raw i) m => Interp (Raw i) (StateT s m) where
  interp = lift . interp

instance Interp (Print i cmd) m => Interp (Print i cmd) (StateT s m) where
  interp = lift . interp

-- | State is a value here, so a failure discards the partial update: rollback.
instance Try m => Try (StateT s m) where
  try (StateT f) = StateT $ \s -> try (f s) >>= \case
    Left e        -> pure (Left e, s)
    Right (a, s') -> pure (Right a, s')
```

- [ ] **Step 4: Run tests**

Run: `nix develop -c cabal test 2>&1 | tail -3`
Expected: `20/20 passed`.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "Repl.IO: stdin/stdout frontend, Try for IO, StateT lifting with rollback"
```

---

### Task 5: The example DSL and its wrapper

**Files:**
- Create: `src/Example/World.hs`, `src/Example/Wrap.hs`, `test/WorldSpec.hs`
- Modify: `repl-theory.cabal`, `test/Main.hs`

**Interfaces:**
- Produces: `data Dir = N | S | E | W`; `data Cmd r where Move :: Dir -> Cmd (); Look :: Cmd String; Take :: String -> Cmd (); Tick :: Cmd Int`; `data World = World { pos, items, bag, time, moves }`; `world0 :: World`; `describe :: World -> String`; `class Monad m => HasWorld m where getWorld :: m World; putWorld :: World -> m (); failWith :: Err -> m a`; instances `HasWorld m => Interp Cmd m`, `HasWorld (PureM i o World)`, `MonadIO m => HasWorld (StateT World m)`; `data Console r where CLook :: Console String; CTake :: String -> Console ()`; `inject :: Console r -> Cmd r`; instances `Interp Cmd m => Interp Console m`, `Parse String Console`, `Render String Console`.

- [ ] **Step 1: Write the failing session tests (spec §8 list) and the keep-semantics test**

`test/WorldSpec.hs`:
```haskell
module WorldSpec (tests) where

import Control.Monad.Except
import Control.Monad.State
import qualified Data.Map.Strict as Map
import Data.Proxy
import Check
import Example.Wrap
import Example.World
import Repl.Core
import Repl.Pure

sess :: [String] -> ([Response String String], World)
sess = runSession (Proxy :: Proxy Console) world0

-- After taking the lamp: it leaves the room, enters the bag, and the attempt is counted.
w1 :: World
w1 = world0 { items = Map.insert (0, 0) [] (items world0), bag = ["lamp"], moves = 1 }

-- A second pure server where failure sits *outside* the state: partial effects persist.
newtype KeepM a = KeepM { unKeep :: ExceptT Err (State World) a }
  deriving (Functor, Applicative, Monad)

instance HasWorld KeepM where
  getWorld = KeepM (lift get)
  putWorld = KeepM . lift . put
  failWith = KeepM . throwError

instance Try KeepM where
  try (KeepM m) = KeepM (lift (runExceptT m))

keep :: (Either Err (Either Err ()), World)
keep = runState (runExceptT (unKeep (try (interp (Take "sword"))))) world0

tests :: [IO Bool]
tests =
  [ check "look / take / look / quit"
      ([Answer (describe world0), Answer "took lamp", Answer (describe w1), Bye], w1)
      (sess ["look", "take lamp", "look", ":quit"])
  , check "a backslash continues the command on the next line"
      ([Answer "took lamp", Bye], w1) (sess ["take \\", "lamp", ":quit"])
  , check "unparsable input does not end the session"
      ([Unparsed ["dance"], Answer (describe world0), Bye], world0)
      (sess ["dance", "look", ":quit"])
  , check "a failing command is reported, and rolled back under PureM"
      ([Failed "no sword here", Answer (describe world0), Bye], world0)
      (sess ["take sword", "look", ":quit"])
  , check "EOF ends the session without Bye"
      ([Answer (describe world0)], world0) (sess ["look"])
  , check "the console cannot reach Move: it is not in the exposed vocabulary"
      ([Unparsed ["move N"], Bye], world0) (sess ["move N", ":quit"])
  , check "under KeepM the failed attempt still counts"
      (Right (Left "no sword here"), 1) (fmap moves keep)
  ]
```

Wire in `WorldSpec`.

- [ ] **Step 2: Verify failure**

Run: `nix develop -c cabal build spec 2>&1 | grep -m1 "Could not find module"`
Expected: `Could not find module 'Example.Wrap'`.

- [ ] **Step 3: Write `src/Example/World.hs`** — the DSL, written as if no REPL existed

```haskell
-- | A toy DSL: a tiny world you can walk around in. Written with no REPL in mind.
-- It is given as (a) a vocabulary GADT and (b) an interpreter, which is all the
-- REPL machinery requires (spec §4).
module Example.World
  ( Dir (..), Cmd (..), World (..), world0, describe
  , HasWorld (..)
  ) where

import Control.Monad.State
import Data.List (delete)
import qualified Data.Map.Strict as Map
import Repl.Core
import Repl.IO (throwErr)
import Repl.Pure (PureM (..), Sess (..))

data Dir = N | S | E | W
  deriving (Eq, Show, Read)

-- | (a) The vocabulary.
data Cmd r where
  Move :: Dir -> Cmd ()
  Look :: Cmd String
  Take :: String -> Cmd ()
  Tick :: Cmd Int

data World = World
  { pos   :: (Int, Int)
  , items :: Map.Map (Int, Int) [String]
  , bag   :: [String]
  , time  :: Int
  , moves :: Int
  } deriving (Eq, Show)

world0 :: World
world0 = World
  { pos = (0, 0)
  , items = Map.fromList [((0, 0), ["lamp"]), ((0, 1), ["key"])]
  , bag = [], time = 0, moves = 0 }

step :: Dir -> (Int, Int) -> (Int, Int)
step N (x, y) = (x, y + 1)
step S (x, y) = (x, y - 1)
step E (x, y) = (x + 1, y)
step W (x, y) = (x - 1, y)

here :: World -> [String]
here w = Map.findWithDefault [] (pos w) (items w)

describe :: World -> String
describe w = unwords
  ["at", show (pos w), "t=" ++ show (time w), "here=" ++ show (here w), "bag=" ++ show (bag w)]

-- | What the interpreter needs from whatever monad it runs in.
class Monad m => HasWorld m where
  getWorld :: m World
  putWorld :: World -> m ()
  failWith :: Err -> m a

modifyWorld :: HasWorld m => (World -> World) -> m ()
modifyWorld f = getWorld >>= putWorld . f

-- | (b) The interpreter — the E capability.
instance HasWorld m => Interp Cmd m where
  interp (Move d) = modifyWorld $ \w -> w { pos = step d (pos w), moves = moves w + 1 }
  interp Look     = describe <$> getWorld
  interp (Take it) = do
    modifyWorld $ \w -> w { moves = moves w + 1 }   -- an attempt counts, even if it fails
    w <- getWorld
    if it `elem` here w
      then putWorld w { items = Map.adjust (delete it) (pos w) (items w), bag = it : bag w }
      else failWith ("no " ++ it ++ " here")
  interp Tick = do
    modifyWorld $ \w -> w { time = time w + 1 }
    time <$> getWorld

-- Two homes for the world: the pure harness and a real stack over IO.

instance HasWorld (PureM i o World) where
  getWorld   = PureM (gets world)
  putWorld w = PureM (modify (\s -> s { world = w }))
  failWith   = PureM . lift . Left

instance MonadIO m => HasWorld (StateT World m) where
  getWorld = get
  putWorld = put
  failWith = throwErr
```

- [ ] **Step 4: Write `src/Example/Wrap.hs`** — what the wrapper author writes

```haskell
{-# LANGUAGE UndecidableInstances #-}
-- | The thin wrapper that makes a subset of the World DSL REPL-able:
-- a sub-vocabulary, a parser, a renderer. Nothing in Example.World changes.
module Example.Wrap (Console (..), inject) where

import Data.List (isSuffixOf)
import Example.World
import Repl.Core
import Repl.Print
import Repl.Read (Parse (..), ParseResult (..))

-- | Exposed at the console: look and take only. No Move, no Tick.
data Console r where
  CLook :: Console String
  CTake :: String -> Console ()

inject :: Console r -> Cmd r
inject CLook      = Look
inject (CTake it) = Take it

-- | Server-side exposure: wherever Cmd is interpreted, so is Console (spec §3.6).
instance Interp Cmd m => Interp Console m where
  interp = interp . inject

-- | A line ending in a backslash continues on the next line.
instance Parse String Console where
  parse ls
    | "\\" `isSuffixOf` last ls = Incomplete
    | otherwise = case words (concatMap strip ls) of
        ["look"]     -> Complete (Some CLook)
        ["take", it] -> Complete (Some (CTake it))
        [":quit"]    -> QuitCmd
        _            -> Invalid
    where strip l = (if "\\" `isSuffixOf` l then init l else l) ++ " "

instance Render String Console where
  render (Resp CLook s)       = s
  render (Resp (CTake it) ()) = "took " ++ it
```

Add `Example.World Example.Wrap` to `exposed-modules`.

- [ ] **Step 5: Run tests**

Run: `nix develop -c cabal test 2>&1 | tail -3`
Expected: `27/27 passed`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "Example: World DSL (given as GADT + Interp) and its console wrapper"
```

---

### Task 6: `Repl.Quake` — Yield, mailbox, withServer

**Files:**
- Create: `src/Repl/Quake.hs`, `test/QuakeSpec.hs`
- Modify: `repl-theory.cabal`, `test/Main.hs`

**Interfaces:**
- Consumes: `Try (StateT s IO)` from Task 4; `Endpoint`, `serverExited`, `Client`, `:+:` from Task 1.
- Produces: `data Yield r where Yield :: Yield ()`; `withServer :: Interp cmd (StateT st IO) => st -> Client (cmd :+: Yield) () -> (forall s. Endpoint s cmd IO -> IO a) -> IO a`.

- [ ] **Step 1: Write the failing tests**

`test/QuakeSpec.hs`:
```haskell
module QuakeSpec (tests) where

import Control.Concurrent (threadDelay)
import Control.Monad (forever)
import Data.List (isInfixOf)
import Check
import Example.Wrap
import Example.World
import Repl.Core
import Repl.Quake

-- A program that was never written for a console: tick forever, yielding each frame.
ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))

tests :: [IO Bool]
tests =
  [ withServer world0 ticker $ \ep -> do
      let con = restrict inject ep
      Right t1 <- submit ep Tick
      threadDelay 350000
      Right t2 <- submit ep Tick
      a <- check "the program keeps running between console commands" True (t2 > t1 + 1)
      Right () <- submit con (CTake "lamp")
      Right s  <- submit con CLook
      b <- check "the console mutates the running program's state" True ("bag=[\"lamp\"]" `isInfixOf` s)
      f <- submit con (CTake "sword")
      c <- check "a failing console command does not kill the server" (Left "no sword here") f
      again <- submit con CLook
      d <- check "the server is still answering after the failure" True (either (const False) (const True) again)
      pure (and [a, b, c, d])
  , withServer world0 (pure ()) $ \ep -> do
      threadDelay 50000
      r <- submit ep Tick
      check "submitting after the program has finished reports server exit" (Left serverExited) r
  , do r <- withServer world0 ticker (\_ -> pure "scope ended")
       check "withServer returns once the callback does (server stopped at Yield)" "scope ended" r
  ]
```

Wire in `QuakeSpec`.

- [ ] **Step 2: Verify failure**

Run: `nix develop -c cabal build spec 2>&1 | grep -m1 "Could not find module"`
Expected: `Could not find module 'Repl.Quake'`.

- [ ] **Step 3: Write `src/Repl/Quake.hs`** and add to `exposed-modules`

```haskell
-- | The Quake cell: a console attached to a program that is already running.
-- Two clients (program, console) share one ambient server; the program chooses
-- when the console may run ('Yield'); the mailbox is the endpoint (spec §3.8–3.9).
module Repl.Quake (Yield (..), withServer) where

import Control.Concurrent
import Control.Concurrent.STM
import Control.Exception (finally)
import Control.Monad (forM_, when)
import Control.Monad.State
import Repl.Core
import Repl.IO ()

-- | A program-chosen point at which pending console commands run.
data Yield r where
  Yield :: Yield ()

data Pending cmd = forall r. Pending (cmd r) (MVar (Either Err r))

data Mailbox cmd = Mailbox { queue :: TQueue (Pending cmd), alive :: TVar Bool }

-- | Frame pacing applied at each Yield, in microseconds.
frame :: Int
frame = 100000

-- | Run @program@ under its interpreter for the duration of the callback, handing the
-- callback an endpoint to the running server. The rank-2 @s@ keeps the endpoint
-- inside the scope; the bracket stops the server (at its next Yield) when the scope ends.
withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd IO -> IO a) -> IO a
withServer st0 program k = do
  q    <- newTQueueIO
  live <- newTVarIO True
  stop <- newTVarIO False
  done <- newEmptyMVar
  let mb = Mailbox q live
      -- Refuse new submissions, and answer any that raced in.
      shutdown = do
        leftovers <- atomically (writeTVar live False >> flushTQueue q)
        forM_ leftovers $ \(Pending _ slot) -> putMVar slot (Left serverExited)
  _ <- forkIO $ (evalStateT (serve mb stop program) st0 `finally` shutdown) `finally` putMVar done ()
  k (endpoint mb) `finally` (atomically (writeTVar stop True) >> takeMVar done)

serve :: Interp cmd (StateT st IO)
      => Mailbox cmd -> TVar Bool -> Client (cmd :+: Yield) () -> StateT st IO ()
serve mb stop = go
  where
    go (Pure ())            = pure ()
    go (Step (InL c) k)     = interp c >>= go . k
    go (Step (InR Yield) k) = do
      drain mb
      halt <- liftIO (readTVarIO stop)
      if halt then pure () else liftIO (threadDelay frame) >> go (k ())

-- | Answer every pending console command in the server's own monad, under try.
drain :: Interp cmd (StateT st IO) => Mailbox cmd -> StateT st IO ()
drain mb = do
  ps <- liftIO (atomically (flushTQueue (queue mb)))
  forM_ ps $ \(Pending c slot) -> try (interp c) >>= liftIO . putMVar slot

endpoint :: Mailbox cmd -> Endpoint s cmd IO
endpoint mb = Endpoint $ \c -> do
  slot <- newEmptyMVar
  accepted <- atomically $ do
    a <- readTVar (alive mb)
    when a (writeTQueue (queue mb) (Pending c slot))
    pure a
  if accepted then takeMVar slot else pure (Left serverExited)
```

- [ ] **Step 4: Run tests**

Run: `nix develop -c cabal test 2>&1 | tail -3`
Expected: `33/33 passed`, completing in under ~5 seconds.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "Repl.Quake: Yield, mailbox endpoint, bracketed withServer"
```

---

### Task 7: The executable — standalone and Quake modes

**Files:**
- Create: `app/Main.hs`
- Modify: `repl-theory.cabal` (add executable stanza)
- Create: `artifacts/logs/smoke-standalone.log`, `artifacts/logs/smoke-quake.log`

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Add the executable stanza to `repl-theory.cabal`**

```cabal
executable repl-theory
  import:         shared
  hs-source-dirs: app
  main-is:        Main.hs
  build-depends:  repl-theory
  ghc-options:    -threaded
```

- [ ] **Step 2: Write `app/Main.hs`**

```haskell
-- | Two ways to run the same repl over the same DSL:
--   repl-theory standalone   — frontend and server share StateT World IO (endpoint = local)
--   repl-theory              — Quake: the world ticks on its own thread; the console attaches
module Main (main) where

import Control.Monad (forever)
import Control.Monad.State (StateT, evalStateT)
import System.Environment (getArgs)
import Example.Wrap
import Example.World
import Repl.Core
import Repl.IO ()
import Repl.Loop
import Repl.Quake

ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))

main :: IO ()
main = getArgs >>= \case
  ["standalone"] ->
    evalStateT (repl @String (local :: Endpoint () Console (StateT World IO))) world0
  _ -> do
    putStrLn "world is ticking; try: look, take lamp, take \\ (multiline), :quit"
    withServer world0 ticker $ \ep -> repl @String (restrict inject ep)
```

- [ ] **Step 3: Build and smoke-test both modes with piped input, saving logs**

Run:
```bash
mkdir -p artifacts/logs
nix develop -c cabal build 2>&1 | tail -1
printf 'look\ntake \\\nlamp\nlook\ndance\ntake sword\n:quit\n' | nix develop -c cabal run -v0 repl-theory -- standalone | tee artifacts/logs/smoke-standalone.log
(printf 'look\n'; sleep 0.5; printf 'take lamp\nlook\n:quit\n') | nix develop -c cabal run -v0 repl-theory | tee artifacts/logs/smoke-quake.log
```
Expected standalone log (prompts and outputs interleave on one stream):
```
> at (0,0) t=0 here=["lamp"] bag=[]
> ... took lamp
> at (0,0) t=0 here=[] bag=["lamp"]
> ?? dance
> error: no sword here
> bye
```
Expected quake log: the header line, then two `look` outputs whose `t=` values differ (the second larger by about 5), `took lamp`, `bag=["lamp"]` in the last look, `bye`, and the process exits.

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "Executable: standalone and Quake console over the World DSL; smoke logs"
```

---

### Task 8: Notes, chapters 1–3

**Files:**
- Create: `notes/01-thesis.md`, `notes/02-wrapping-an-existing-dsl.md`, `notes/03-real-and-abstract.md`

Each chapter cites the module(s) that back it. Write the following content.

- [ ] **Step 1: `notes/01-thesis.md`**

```markdown
# 1. What a REPL is

*Code: `src/Repl/Core.hs`, `src/Repl/Loop.hs`.*

## The question

A monadic DSL exists. It was not written with a REPL in mind. What structure on a
monad is *semantically sufficient* to run (a subset of) that DSL as a REPL — a
real one on a terminal, or an abstract one (a pure trace, a test harness) — and,
Quake-console style, to do so while a program in the DSL is running?

## Interfaces, clients, servers

Vocabulary follows Hancock–Setzer (*Interactive programs in dependent type theory*)
and Niu–Spivak (*Polynomial Functors*).

- An **interface** is a family of commands indexed by their response type: a GADT
  `cmd :: Type -> Type`. As a polynomial functor, `P X = Σ (c : cmd r). (r → X)`:
  positions are commands, directions are responses.
- A **client** of an interface is a term of the free monad on it. It *chooses* a
  command and must accept any response. `Client cmd` in `Repl.Core` is the freer
  encoding; every `Step` is a place where control could pass elsewhere.
- A **server** accepts any command and *chooses* the response. Abstractly it is a
  coalgebra `νX. Π (c : cmd r). (r × X)`. Here servers are **ambient**: a
  typeclass `Interp cmd m` says "the monad we are in answers `cmd`". This is the
  same choice monad transformers make — the server is the base monad — and it buys
  the same thing: there is exactly one `m`, so everyone who interprets `cmd` in it
  reaches the same server. The cost is that the server is not a first-class,
  steppable value. Chapter 6 says what that would add.
- **Pairing** a client with the ambient server is a fold: `run`.

## Roles are per interface

Who is the server? The one who *answers*. Against the DSL's interface the
interpreter is the unique server, and both the DSL program and the REPL are
clients — they choose commands. This is the X11 topology: the interpreter is the
X server, the running program and the console are two X clients of one display.
"Server" has nothing to do with size or remoteness; it names a quantifier
polarity (`Π` then `Σ`) at one interface. One component usually plays both
roles against different interfaces: the REPL is a client of the DSL and a server
of the terminal.

## The REPL as a square

There are two alphabets, an outer one for the REPL and an inner one for the DSL,
each with a forward and a backward half:

```
        outer (REPL, monad n)          inner (DSL server, monad m)
forward    i      ── R ──▶  Some cmd  ── S ──▶  E: cmd ──▶ Resp cmd
backward   o      ◀── P ──  Response  ◀── S ──  (reply)
                      L: iterate, terminate            Try: recover
```

| capability | where | constraint | meaning |
|---|---|---|---|
| **R** Read   | `n` | `Interp (Read i cmd) n` | obtain a *command* (parsing included), or report EOF / unparsable input |
| **S** Submit | `n → m` | a value `Endpoint s cmd n` | hand a command to a running server and wait for its result or failure |
| **E** Eval   | `m` | `Interp cmd m` | the DSL's own interpreter, untouched |
| **Try**      | `m` | `Try m` | failure observable as a value, so the server answers `Failed` instead of dying |
| **P** Print  | `n` | `Interp (Print i cmd) n` | render a `Response` |
| **L** Loop   | `n` | `Monad n` | recursion; stop on `Bye` / `EOF` |

`Some cmd` and `Resp cmd` are the same existential at two moments — a command
before and after it is answered. The response type `r` is born in E, travels
inside `Resp`, and is eliminated only in P's `Render` instance; `repl` never
mentions it.

## Why S is a value, not a constraint

`interp :: cmd r -> m r` is a call from *inside* `m`. When the server is already
running — a program's `run` is mid-execution — the console is outside that
computation and needs a method that crosses monads. A constraint on `n` ("this
monad can submit somewhere") has the wrong shape: a running server is reached
through a *handle* (a socket, a channel, a display connection) that you obtain
by starting it and can hold several of. So:

```haskell
newtype Endpoint s cmd n = Endpoint { submit :: forall r. cmd r -> n (Either Err r) }
```

`Interp cmd m` and `Endpoint s cmd n` are the same natural transformation
`cmd ⇒ n` in two social positions: ambient ("the monad I am in can do this") and
first-class ("here is a thing that can do this"). `local` turns the former into
the latter when `n = m`; `withServer` (chapter 4) builds one for a server on
another thread. The tag `s` bounds the endpoint's lifetime (chapter 5).

## The answer

```haskell
repl :: (Interp (Read i cmd) n, Interp (Print i cmd) n) => Endpoint s cmd n -> n ()
```

A monad `n` hosts an automatic REPL frontend for `cmd` iff it interprets
`Read i cmd` and `Print i cmd` and holds an `Endpoint s cmd n`. A monad `m`
hosts a server iff it interprets `cmd` and exposes failure as a value; every
such `m` yields a `local` endpoint. R, E, P are interface constraints, S is a
value, Try is the one control constraint. `repl` is the only REPL-specific term
in the code, and it is ten lines.
```

- [ ] **Step 2: `notes/02-wrapping-an-existing-dsl.md`**

```markdown
# 2. Wrapping a DSL that was not written for this

*Code: `src/Example/World.hs`, `src/Example/Wrap.hs`, `test/WorldSpec.hs`.*

## What the machinery assumes the DSL is

Two things, and nothing REPL-specific:

```haskell
data Cmd r where            -- (a) the vocabulary
  Move :: Dir -> Cmd ()
  Look :: Cmd String
  Take :: String -> Cmd ()
  Tick :: Cmd Int

instance HasWorld m => Interp Cmd m where ...   -- (b) the interpreter
```

`Example.World` is exactly this. `HasWorld` is the interpreter's own statement
of what it needs from a monad (state access and a way to fail); the REPL never
sees it.

## The spectrum: how much of the syntax the encoding preserves

"Free monad over the vocabulary" is not a claim about how a DSL was built; it is
the *universal* type of programs over that vocabulary, and every other monad
supporting the operations is an interpretation of it. The question for a REPL is
how much of that syntax the given encoding lets it observe.

| DSL given as | to obtain (a) + (b) | the REPL loses |
|---|---|---|
| freer / operational (GADT + interpreter) | already there | nothing |
| mtl class `class Monad m => MonadWorld m` | write one constructor per method; `instance MonadWorld (Client Cmd)` makes existing *polymorphic* programs into `Client Cmd` terms; the existing concrete instance is `Interp` | nothing, but the reification is by hand, and programs must be `m`-polymorphic to be stepped |
| concrete stack `type World = StateT S IO`, operations as functions | no `Cmd` exists; the best available vocabulary is a hand list `[(String, World ())]` | stepping — so no `Yield`, so no Quake cell; only the plain REPL |

The mtl reification is mechanical:

```haskell
class Monad m => MonadWorld m where
  look :: m String
  take :: String -> m ()

data Cmd r where Look :: Cmd String; Take :: String -> Cmd ()

instance MonadWorld (Client Cmd) where
  look = send Look
  take = send . Take
```

Any `forall m. MonadWorld m => m a` instantiates at `Client Cmd` and becomes a
steppable program. A value already at type `StateT S IO a` has been interpreted;
two syntactically different programs with the same behaviour are the same value,
and nothing can recover the steps.

## Exposing a subset

`Example.Wrap` exposes `look` and `take` at the console and hides `Move` and
`Tick`. A sub-vocabulary is a GADT with an inclusion:

```haskell
data Console r where CLook :: Console String; CTake :: String -> Console ()
inject :: Console r -> Cmd r
```

It can be exposed on either side of S, and both are one line:

- **server side** — `instance Interp Cmd m => Interp Console m where interp = interp . inject`:
  wherever the full DSL is interpreted, the subset is too. Used by the standalone REPL.
- **endpoint side** — `restrict inject ep`: a handle to a full-`Cmd` server becomes a
  handle to a `Console` server. Used by the Quake console, whose server runs the whole DSL.

No transformer is involved in exposure. `test/WorldSpec.hs` checks that `move N`
typed at the console is `Unparsed`: the vocabulary boundary is the parser's.

## The wrapper author's whole job

1. `instance Parse String Console` — the parser, including the multiline rule.
2. `instance Render String Console` — the renderer.
3. `inject`, and one of the two exposure lines above.
4. For the Quake console only: one `Yield` per frame in the program (chapter 4).

`Example.World` is untouched.
```

- [ ] **Step 3: `notes/03-real-and-abstract.md`**

```markdown
# 3. The same REPL, real and abstract

*Code: `src/Repl/Read.hs`, `src/Repl/Print.hs`, `src/Repl/Pure.hs`, `src/Repl/IO.hs`,
`app/Main.hs`, `test/LoopSpec.hs`.*

`repl` and the DSL are fixed. What varies between a terminal and a test harness is
the instances for the outer alphabet, and nothing else.

## Reading is layered

R produces a *command*, not text — the Lisp division of labour: `read` yields a
datum, `eval` never sees characters. Under `Read` sits a primitive `Raw` that
yields one chunk of input with a prompt kind, and a `Parse i cmd` class whose
verdict on the accumulated chunks is `Incomplete | Invalid | QuitCmd | Complete`.
The `Read` instance is written once, generically, and loops on `Incomplete`:

```haskell
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m
```

The buffer is local to one `Read`; the monad carries no reader state. Multiline
input therefore lives entirely inside R — adding it changed zero lines of
`repl`, E, P, or the Quake scheduler. `test/ReadSpec.hs` exercises it against a
list-backed `Raw`.

## Printing is symmetric

P receives a `Response i (Resp cmd)` and its `Render o cmd` instance chooses the
output alphabet and eliminates the existential response type. `Unparsed` carries
the whole failed span; `Failed` carries the server's error; `Bye` is a value, so a
test can assert on it.

## The two frontends

| | real (`Repl.IO`) | abstract (`Repl.Pure`) |
|---|---|---|
| monad | `IO`, or `StateT World IO` via lifting instances | `PureM i o st = StateT (Sess i o st) (Either Err)` |
| `Raw` | prompt, `hFlush`, `isEOF`, `getLine` | pop `inputs` |
| `Print` | `putStrLn . renderResponse . fmap render` | append `fmap render r` to `outputs` |
| `Try` | catch `SomeException`, `displayException` | run the inner `Either`, restore state on `Left` |
| endpoint | `local` (standalone) or `withServer` (Quake) | `local` |

`runSession :: Proxy cmd -> st -> [i] -> ([Response i o], st)` is a whole REPL
session as a pure function. It is the test harness for everything in
`test/LoopSpec.hs` and `test/WorldSpec.hs`, and it is also the honest definition
of "abstract REPL": same loop, different partner on the outer interface.

## Running it

```
nix develop -c cabal run repl-theory -- standalone
```

runs frontend and server in one `StateT World IO`; the endpoint is `local`. The
lifting instances in `Repl.IO` (`Interp (Raw i) m => Interp (Raw i) (StateT s m)`
and likewise for `Print`, `Try`) are what let the frontend live in the server's
own stack. Chapter 4 runs the same `repl` against a server on another thread.
```

- [ ] **Step 4: Commit**

```bash
git add notes
git commit -m "Notes: chapters 1-3 (thesis, wrapping a DSL, real vs abstract)"
```

---

### Task 9: Notes chapters 4–6, README, devlog

**Files:**
- Create: `notes/04-quake.md`, `notes/05-recovery-and-lifetimes.md`, `notes/06-further-directions.md`, `README.md`
- Modify: `artifacts/devlog.md` (append)

- [ ] **Step 1: `notes/04-quake.md`**

```markdown
# 4. A console on a running program

*Code: `src/Repl/Quake.hs`, `app/Main.hs`, `test/QuakeSpec.hs`.*

## Fan-in is not free

A client can address many servers for nothing: interfaces have a coproduct, and a
`Client (P :+: Q)` just issues commands from either vocabulary. The other direction
has no canonical construction. Two clients of one server — here the running
program and the console — must be *interleaved*, and the free monad offers no
interleaving; something must choose whose command goes next. That something is a
scheduler, and the X server has the same job: it serializes requests from all
its clients.

## Two independent choices

"Console goes through the program" versus "console reaches the interpreter
directly" is one axis; "who decides when" is another:

| | timing: **program yields** (cooperative) | timing: **interpreter schedules** (preemptive at bind) |
|---|---|---|
| vocabulary: **program's own API** | Emacs, Lua-scripted applications | odd: an exposed API interrupted mid-invariant |
| vocabulary: **sub-interface of the interpreter** | **Quake** — cvars and game commands, drained at the frame boundary | debugger / `xdotool` — full power, no consistency guarantees |

Going through the program means the program must be a *server* of its exposed
API while remaining a client of the interpreter — a `[P, Q]`-coalgebra, which an
ordinary `Client P ()` is not. Reaching the interpreter directly leaves the
program untouched but puts the scheduling burden on the interpreter. Both pay for
fan-in; they pay in different places. Preemption at bind granularity is cheap
but lets the console change `A` between a program's `x <- readA` and
`writeB (f x)`.

Quake sits in the mixed cell: sub-interface vocabulary (the console bypasses the
game to reach engine state), program-chosen timing (the console is drained once
per frame, when the program's invariants hold). It is powerful *and* safe, and it
costs the program one line per frame. That is the cell implemented here.

## Yield

```haskell
data Yield r where Yield :: Yield ()
ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))
```

The program gains one summand and one command. This is the only edit to a
pre-existing program, and it is the only place anything transformer-like — a
coroutine's `yield` — appears in the design. It requires the program to be a
`Client`, i.e. to have kept its syntax (chapter 2).

## withServer

```haskell
withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd IO -> IO a) -> IO a
```

`withServer` forks the program under its interpreter and hands the callback an
endpoint backed by a mailbox: `submit` enqueues the command with a reply slot and
blocks on the slot. The server's `Yield` handler drains the mailbox, runs each
command in the server's own monad under `try`, fills the slots, paces the frame,
and resumes the program. The interpreter is ambient in one `StateT World IO`, so
the program and every drained command provably touch the same state — and the
console reaches *that* server because it holds *that* endpoint. Server identity
is a runtime value, like an X client's display connection; two running servers
of the same `cmd` are two endpoints.

`app/Main.hs` attaches the console with `repl @String (restrict inject ep)`: the
server runs the whole DSL, the console sees `look` and `take`. Type `look` twice
and `t=` has advanced — the world kept ticking while you typed.
```

- [ ] **Step 2: `notes/05-recovery-and-lifetimes.md`**

```markdown
# 5. Recovery, and who outlives whom

*Code: `Try` instances in `src/Repl/Pure.hs`, `src/Repl/IO.hs`; `KeepM` in
`test/WorldSpec.hs`; `withServer` in `src/Repl/Quake.hs`.*

## A failing command must not kill the console

`Try m` makes failure a value. `local` and the Quake `drain` both run
`try (interp c)`, so the frontend receives `Left e` and prints `Failed e`, and
the loop continues. `Unparsed` and `Bye` never cross to the server; they are
frontend verdicts.

## Rollback or keep is a choice of stack

Whether a failed command's partial effects persist is decided by where `Either`
sits relative to the state:

| stack | `try` | on failure |
|---|---|---|
| `StateT s (Either e)` — `PureM` | run the inner `Either`, restore `s` on `Left` | **rollback** |
| `StateT s IO` with exceptions — `Repl.IO` | `try` the underlying action, restore `s` on `Left` | **rollback** (state is a value) |
| `ExceptT e (State s)` — `KeepM` in the tests | `lift . runExceptT` | **keep**: `s` has already moved on |

`Take "sword"` increments `moves` before discovering there is no sword.
`test/WorldSpec.hs` shows `moves == 0` afterwards under `PureM` and `moves == 1`
under `KeepM`, with the same interpreter and the same failure message. The DSL
did not choose; the monad did.

## Lifetimes are handler scopes

An endpoint is a handle to a server, and "lifetime" here means the *extent over
which an interpretation is in force* — handler scope — not a runtime notion. A
forked thread is one model; the dynamic extent of `runStateT` in the pure
harness is another, and a `local` endpoint escaping it would be a server with no
state behind it. The required relation is *endpoint ⊆ server ⊆ scope*.

`withServer` enforces it with the `ST`/region pattern plus a bracket:

- **Endpoint outliving server — a type error.** `s` is a skolem inside the
  callback: an `Endpoint s cmd IO` cannot be returned, stored in an outer
  `IORef`, or captured in another thread's result.
- **Server outliving endpoint — impossible by construction.** When the callback
  returns or throws, `withServer` sets a stop flag, the program halts at its next
  `Yield`, and `withServer` waits for it.
- **Server finishing before the frontend — runtime.** Program termination is not
  in the type. The mailbox marks itself dead, drains and answers anything that
  raced in with `Left serverExited`, and later submissions get the same. `repl`
  prints `error: server exited` and carries on; `test/QuakeSpec.hs` covers both
  the before-enqueue and after-enqueue paths.

Regions make scopes *nest*: nested `withServer`s are a stack of servers, each
alive strictly inside the one below — the same shape as a transformer stack, for
the same reason. Chapter 6 says what linear types would relax.
```

- [ ] **Step 3: `notes/06-further-directions.md`**

```markdown
# 6. Further directions

None of these are implemented; each is a paragraph on what the present design
would gain.

## Servers as state-threading coalgebras

The ambient server (`Interp cmd m`) gave us identity for free and cost us the
server as a value. The abstract picture has `Server cmd m = ∀r. cmd r → m (r, Server cmd m)`:
state threaded explicitly, so a server can be stepped, snapshotted, replayed and
handed two different ones to two clients when independence is wanted.
`Endpoint` is this object in *running* form — the state lives behind the handle
instead of in the type — which is why endpoints could be first-class without
giving up the ambient interpreter for the DSL itself.

## Composition: `+`, `⊗`, layers, `[P, Q]`

Polynomial functors give four composition operators where transformer stacks
give one. `+` lets a client speak several vocabularies; `⊗` puts independent
servers side by side (two X displays) as opposed to one server for a sum
(one display handling drawing and input, whose halves may share state);
a lens `Q → P` or a stateful `[P, Q]`-coalgebra layers a server on another —
the transformer case, seen from the interface side, with `lift` as the
inclusion lens. `Repl.Read` is one such layer (server of `Read`, client of `Raw`).

## Lifetimes × wiring

| discipline | lifetimes | wiring | analogue |
|---|---|---|---|
| ambient `Interp` (transformers) | one stack | path (`lift`) | transformer stack |
| region-tagged endpoints (this project) | tree: nested scopes | any, within a scope | `ST`, `withFile`, regions |
| linear endpoints | any partial order the dataflow realises | any | Poly wiring diagrams |

Regions constrain *when* an interpretation is in force, not *who* may talk to it:
within a scope any client may hold any in-scope endpoint. Linear types decouple
lifetime from lexical scope: an endpoint lives as long as the value flows —
created here, moved to another component, closed there — so servers may be born
and die in any order the program's dataflow allows. That is the wiring-diagram
picture with lifetimes attached: client/server as a means of monad composition
whose connection topology is a graph rather than a stack. The natural next rung
is **session types**, where a linear endpoint also carries a protocol and the
client/server duality becomes literal type duality. Not adopted here because
`-XLinearTypes` interacts poorly with ordinary `IO`/`StateT` code and would pull
in `linear-base`, and the Quake example has exactly one nested lifetime.

## Stateful REPLs

The REPL here is stateless: parse and render are pure functions of one line's
history. A REPL with `let` bindings, command history, or a prompt that reflects
state is a *stateful translator* between the outer and inner alphabets — a
coalgebra on `[Cmd, Text]` in Spivak's terms — and would become a fourth
`Interp` instance carrying its own state, still invisible to `repl`.
```

- [ ] **Step 4: `README.md`**

```markdown
# REPL as a type

What does a monad need so that an existing, non-REPL-aware DSL can be run as a
REPL — on a terminal, as a pure test session, or as a Quake-style console
attached to a running program?

Answer, in one line: the frontend monad must interpret `Read i cmd` and
`Print i cmd` and hold an `Endpoint s cmd n`; the server monad must interpret
`cmd` and expose failure as a value. See `notes/`.

| | |
|---|---|
| `notes/01` … `06` | the argument, chapter by chapter, each citing the code that backs it |
| `src/Repl/*`      | Core, Read, Print, Loop, Pure, IO, Quake — ~300 lines |
| `src/Example/*`   | a toy DSL given as GADT + interpreter, and its console wrapper |
| `docs/superpowers/specs/` | the design spec |

```
nix develop -c cabal test                          # every claim in the notes that is checkable
nix develop -c cabal run repl-theory -- standalone # frontend and server in one monad
nix develop -c cabal run repl-theory               # the world ticks; the console attaches
```
```

- [ ] **Step 5: Append to `artifacts/devlog.md`**

```markdown

## 2026-09-05 — implementation

Built per the plan in docs/superpowers/plans/2026-09-05-repl-theory.md.
Deviations from the spec, all recorded in the notes: `Endpoint.submit` is
rank-2 (`forall r. cmd r -> n (Either Err r)`) so `restrict` is a
one-liner; `Print i cmd` drops the phantom `o` (the `Render o cmd` instance
chooses it) to avoid ambiguous types in `repl`; reader constructors are
`NoParse`/`QuitRead`/`QuitCmd` to avoid clashing with `Response`.
`repl` needs `-XAllowAmbiguousTypes` and is called as `repl @String ep`.
Smoke logs: artifacts/logs/.
```

- [ ] **Step 6: Final verification and commit**

Run: `nix develop -c cabal test 2>&1 | tail -2 && git status --short | wc -l`
Expected: `33/33 passed`, then the count of files to commit.

```bash
git add -A
git commit -m "Notes: chapters 4-6, README, devlog"
```
