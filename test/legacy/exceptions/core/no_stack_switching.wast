;; Test that legacy exception handling cannot be mixed with stack switching in
;; the same module.

;; Shared `tag` and `throw` are allowed with stack switching when legacy EH is
;; not used.

(module
  (type $ft0 (func))
  (type $ct0 (cont $ft0))
  (type $ft1 (func (param i32)))
  (type $ct1 (cont $ft1))
  (rec
    (type $ft_swap (func (param (ref null $ct_swap))))
    (type $ct_swap (cont $ft_swap))
  )

  (tag $e (param i32))
  (tag $yield (param i32) (result i32))
  (tag $swap)

  (func $suspend_fn (param $x i32)
    (local.get $x)
    (suspend $yield)
    (drop)
  )
  (func $throw_fn
    (i32.const 99)
    (throw $e)
  )
  (func $never
    (unreachable)
  )
  (func $peer1 (type $ft_swap)
    (local $next (ref null $ct_swap))
    (local.set $next (local.get 0))
    (switch $ct_swap $swap (local.get $next))
    (drop)
  )
  (func $peer2 (type $ft_swap)
    (drop (local.get 0))
  )
  (elem declare func $suspend_fn $throw_fn $never $peer1 $peer2)

  (func (export "suspend-resume") (result i32)
    (local $k (ref null $ct1))
    (block $h (result i32 (ref $ct1))
      (i32.const 10)
      (cont.new $ct1 (ref.func $suspend_fn))
      (cont.bind $ct1 $ct0)
      (resume $ct0 (on $yield $h))
      (return (i32.const 0))
    )
    (local.set $k)
    (resume $ct0
      (cont.bind $ct1 $ct0 (i32.const 1) (local.get $k))
    )
  )

  (func (export "throw-in-cont")
    (cont.new $ct0 (ref.func $throw_fn))
    (resume $ct0)
  )

  (func (export "resume-throw")
    (i32.const 42)
    (cont.new $ct0 (ref.func $never))
    (resume_throw $ct0 $e)
  )

  (func (export "switch-peers") (result i32)
    (resume $ct_swap (on $swap switch)
      (cont.new $ct_swap (ref.func $peer2))
      (cont.new $ct_swap (ref.func $peer1))
    )
    (i32.const 7)
  )

  (func (export "nullcontref-user") (result i32)
    (ref.is_null (ref.null nocont))
  )
)
(assert_return (invoke "suspend-resume") (i32.const 10))
(assert_exception (invoke "throw-in-cont"))
(assert_exception (invoke "resume-throw"))
(assert_return (invoke "switch-peers") (i32.const 7))
(assert_return (invoke "nullcontref-user") (i32.const 1))

;; Legacy exception handling and stack switching may still coexist and interact
;; across separate modules.

(module
  (type $ft (func))
  (type $ct (cont $ft))

  (tag $e (export "e"))
  (tag $yield)

  (func $worker
    (suspend $yield)
  )
  (func $never
    (unreachable)
  )
  (elem declare func $worker $never)

  (func (export "suspend-resume") (result i32)
    (block $h (result (ref $ct))
      (resume $ct (on $yield $h) (cont.new $ct (ref.func $worker)))
      (return (i32.const 0))
    )
    (resume $ct)
    (i32.const 42)
  )

  (func (export "resume-throw")
    (resume_throw $ct $e (cont.new $ct (ref.func $never)))
  )
)
(register "stack-switching")

(module
  (tag $e (import "stack-switching" "e"))
  (func $suspend-resume (import "stack-switching" "suspend-resume") (result i32))
  (func $resume-throw (import "stack-switching" "resume-throw"))

  (func (export "call-stack-switching") (result i32)
    try (result i32)
      call $suspend-resume
    catch_all
      i32.const 0
    end
  )

  (func (export "catch-resume-throw") (result i32)
    try (result i32)
      call $resume-throw
      i32.const 0
    catch $e
      i32.const 1
    end
  )

  (func (export "catch-legacy") (result i32)
    try (result i32)
      throw $e
      i32.const 0
    catch $e
      i32.const 7
    end
  )
)
(register "legacy")
(assert_return (invoke "call-stack-switching") (i32.const 42))
(assert_return (invoke "catch-resume-throw") (i32.const 1))
(assert_return (invoke "catch-legacy") (i32.const 7))

(module
  (type $ft (func (result i32)))
  (type $ct (cont $ft))

  (func $catch-legacy (import "legacy" "catch-legacy") (result i32))
  (elem declare func $catch-legacy)

  (func (export "resume-legacy") (result i32)
    (resume $ct (cont.new $ct (ref.func $catch-legacy)))
  )
)
(assert_return (invoke "resume-legacy") (i32.const 7))


;; Legacy exception handling + non-empty tag result types (validation error)

(assert_invalid
  (module
    (tag (result i32))
    (func
      try
      end
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (import "m" "t" (tag (result i32)))
    (func
      try
      end
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (tag (result i32))
    (tag $e)
    (func
      try
      catch $e
      end
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (tag (result i32))
    (func
      try
      catch_all
        rethrow 0
      end
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (tag (result i32))
    (func
      try
      delegate 0
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (tag (result i32))
    (func
      unreachable
      try
      end
    )
  )
  "legacy exception handling"
)

(assert_invalid
  (module
    (tag (result i32))
    (func)
    (func
      try
      end
    )
  )
  "legacy exception handling"
)


;; Text format: continuation type (cont $ft) + legacy exception handling

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (sub (cont $ft))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(rec "
      "(type $ft (func (param (ref null $ct)))) "
      "(type $ct (cont $ft))"
    ") "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(tag $e) "
    "(func try catch $e end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try catch_all rethrow 0 end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try delegate 0)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func unreachable try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func) "
    "(func try end)"
  )
  "legacy exception handling"
)


;; Text format: cont and nocont abstract heap types in type definitions

(assert_malformed
  (module quote
    "(type (func (param contref))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type (func (result nullcontref))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type (func (param (ref cont)))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type (func (param (ref nocont)))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type (struct (field contref))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type (array nullcontref)) "
    "(func try end)"
  )
  "legacy exception handling"
)


;; Text format: cont and nocont in imports

(assert_malformed
  (module quote
    "(import \"m\" \"f\" (func (param contref))) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(import \"m\" \"g\" (global contref)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(import \"m\" \"g\" (global nullcontref)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(import \"m\" \"t\" (table 0 contref)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(import \"m\" \"e\" (tag (param contref))) "
    "(func try end)"
  )
  "legacy exception handling"
)


;; Text format: cont and nocont in module definitions

(assert_malformed
  (module quote
    "(tag (param contref)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag (param nullcontref)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(global contref (ref.null cont)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(global nullcontref (ref.null nocont)) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(table 0 contref) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(table 0 nullcontref) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(elem contref) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(elem nullcontref) "
    "(func try end)"
  )
  "legacy exception handling"
)


;; Text format: cont and nocont in function signatures, locals, and blocks

(assert_malformed
  (module quote
    "(func (param contref) try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func (param nullcontref) try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func (result contref) try end unreachable)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func (local contref) try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func (local nullcontref) try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try (result contref) unreachable end drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end block (result contref) unreachable end drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end block (result nullcontref) unreachable end drop)"
  )
  "legacy exception handling"
)


;; Text format: instructions with cont and nocont immediates + legacy EH

(assert_malformed
  (module quote
    "(func try end ref.null cont drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end ref.null nocont drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end unreachable select (result contref) drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end unreachable select (result nullcontref) drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func ref.null cont drop) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end) "
    "(func ref.null cont drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try end) "
    "(func unreachable ref.null nocont drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try delegate 0) "
    "(func ref.null cont drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(func try catch_all rethrow 0 end) "
    "(func ref.null nocont drop)"
  )
  "legacy exception handling"
)


;; Text format: catchless try + each stack-switching instruction

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func $f) "
    "(elem declare func $f) "
    "(func try end ref.func $f cont.new $ct drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try end ref.null $ct cont.bind $ct $ct drop)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try end suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try end ref.null $ct resume $ct)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(tag $t) "
    "(func "
      "try end "
      "block $h (result (ref null $ct)) "
        "ref.null $ct "
        "resume $ct (on $t $h) "
        "return "
      "end "
      "drop"
    ")"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(tag $t) "
    "(func try end ref.null $ct resume $ct (on $t switch))"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(tag $e) "
    "(func try end ref.null $ct resume_throw $ct $e)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(tag $e) "
    "(tag $t) "
    "(func "
      "try end "
      "block $h (result (ref null $ct)) "
        "ref.null $ct "
        "resume_throw $ct $e (on $t $h) "
        "return "
      "end "
      "drop"
    ")"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft (func)) "
    "(type $ct (cont $ft)) "
    "(func try end unreachable resume_throw_ref $ct)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(type $ft0 (func)) "
    "(type $ct0 (cont $ft0)) "
    "(type $ft1 (func (param (ref $ct0)))) "
    "(type $ct1 (cont $ft1)) "
    "(tag $t) "
    "(func try end ref.null $ct1 switch $ct1 $t)"
  )
  "legacy exception handling"
)


;; Text format: try-catch, try-catch_all-rethrow, try-delegate, ordering,
;; nesting, and unreachable code with suspend

(assert_malformed
  (module quote
    "(tag $e) "
    "(tag $t) "
    "(func try catch $e end suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try catch_all rethrow 0 end suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try delegate 0 suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func suspend $t try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try end) "
    "(func suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func suspend $t) "
    "(func try end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $e) "
    "(tag $t) "
    "(func try suspend $t catch $e end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $e) "
    "(tag $t) "
    "(func try catch $e suspend $t end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try catch_all suspend $t end)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func unreachable try end) "
    "(func suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func try end) "
    "(func unreachable suspend $t)"
  )
  "legacy exception handling"
)

(assert_malformed
  (module quote
    "(tag $t) "
    "(func unreachable try end suspend $t)"
  )
  "legacy exception handling"
)


;; Binary format: continuation type 0x5d (cont) + legacy exception handling

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\08\02\60\00\00\50\00\5d\00"    ;; Type section: type 0 = func () -> (), type 1 = sub (cont 0)
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\09\01"                         ;; Code section: 1 func
    "\07\00\06\40\07\00\0b\0b"          ;;   len 7, 0 locals, try void catch 0 end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\06\40\19\09\00\0b\0b"       ;;   len 8, 0 locals, try void catch_all rethrow 0 end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\08\01"                         ;; Code section: 1 func
    "\06\00\06\40\18\00\0b"             ;;   len 6, 0 locals, try void delegate 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\08\01"                         ;; Code section: 1 func
    "\06\00\00\06\40\0b\0b"             ;;   len 6, 0 locals, unreachable, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = func () -> (), type 1 = cont 0
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0a\0a\02"                         ;; Code section: 2 funcs
    "\02\00\0b"                         ;;   func 0: len 2, 0 locals, end
    "\05\00\06\40\0b\0b"                ;;   func 1: len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)


;; Binary format: cont (0x68) and nocont (0x75) types + legacy exception handling

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\08\02\60\00\00\60\01\68\00"    ;; Type section: type 0 = ()->(), type 1 = (contref)->()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\08\02\60\00\00\60\01\75\00"    ;; Type section: type 0 = ()->(), type 1 = (nullcontref)->()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\09\02\60\00\00\60\01\64\68\00" ;; Type section: type 0 = ()->(), type 1 = ((ref cont))->()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\09\02\60\00\00\60\01\64\75\00" ;; Type section: type 0 = ()->(), type 1 = ((ref nocont))->()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\04\04\01\68\00\00"                ;; Table section: 1 table (contref, min 0)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\06\06\01\68\00\d0\68\0b"          ;; Global section: 1 global (contref, ref.null cont)
    "\0a\07\01"                         ;; Code section: 1 func
    "\05\00\06\40\0b\0b"                ;;   len 5, 0 locals, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\09\01"                         ;; Code section: 1 func
    "\07\01\01\68"                      ;;   len 7, 1 local entry (1 contref)
    "\06\40\0b\0b"                      ;;   try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\09\01"                         ;; Code section: 1 func
    "\07\01\01\75"                      ;;   len 7, 1 local entry (1 nullcontref)
    "\06\40\0b\0b"                      ;;   try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\06\40\0b"                   ;;   len 8, 0 locals, try void end
    "\d0\68\1a\0b"                      ;;   ref.null cont, drop, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\06\40\0b"                   ;;   len 8, 0 locals, try void end
    "\d0\75\1a\0b"                      ;;   ref.null nocont, drop, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\0b"                   ;;   len 10, 0 locals, try void end
    "\00\1c\01\68\1a\0b"                ;;   unreachable, select (result contref), drop, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\0b"                   ;;   len 10, 0 locals, try void end
    "\00\1c\01\75\1a\0b"                ;;   unreachable, select (result nullcontref), drop, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0a\0d\02"                         ;; Code section: 2 funcs
    "\05\00\d0\68\1a\0b"                ;;   func 0: len 5, ref.null cont, drop, end
    "\05\00\06\40\0b\0b"                ;;   func 1: len 5, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0a\0d\02"                         ;; Code section: 2 funcs
    "\05\00\06\40\0b\0b"                ;;   func 0: len 5, try void end, end
    "\05\00\d0\68\1a\0b"                ;;   func 1: len 5, ref.null cont, drop, end
  )
  "legacy exception handling"
)


;; Binary format: catchless try + each stack-switching instruction (0xe0-0xe6)

;; cont.new (0xe0)
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\09\05\01\03\00\01\00"             ;; Elem section: declarative, elemkind 0, [func 0]
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\0b"                   ;;   len 10, 0 locals, try void end
    "\d2\00\e0\01\1a\0b"                ;;   ref.func 0, cont.new 1, drop, end
  )
  "legacy exception handling"
)

;; cont.bind (0xe1)
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0d\01"                         ;; Code section: 1 func
    "\0b\00\06\40\0b"                   ;;   len 11, 0 locals, try void end
    "\d0\01\e1\01\01\1a\0b"             ;;   ref.null 1, cont.bind 1 1, drop, end
  )
  "legacy exception handling"
)

;; suspend (0xe2) without any cont type in the module
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\09\01"                         ;; Code section: 1 func
    "\07\00\06\40\0b"                   ;;   len 7, 0 locals, try void end
    "\e2\00\0b"                         ;;   suspend 0, end
  )
  "legacy exception handling"
)

;; resume (0xe3) with empty handlers
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\0b"                   ;;   len 10, 0 locals, try void end
    "\d0\01\e3\01\00\0b"                ;;   ref.null 1, resume 1 [], end
  )
  "legacy exception handling"
)

;; resume (0xe3) with (on $t $h)
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\15\01"                         ;; Code section: 1 func
    "\13\00\06\40\0b"                   ;;   len 19, 0 locals, try void end
    "\02\63\01"                         ;;   block (result (ref null 1))
    "\d0\01\e3\01\01\00\00\00"          ;;     ref.null 1, resume 1 [(on 0 0)]
    "\0f\0b\1a\0b"                      ;;     return, end, drop, end
  )
  "legacy exception handling"
)

;; resume (0xe3) with (on $t switch)
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0e\01"                         ;; Code section: 1 func
    "\0c\00\06\40\0b"                   ;;   len 12, 0 locals, try void end
    "\d0\01\e3\01\01\01\00\0b"          ;;   ref.null 1, resume 1 [(on 0 switch)], end
  )
  "legacy exception handling"
)

;; resume_throw (0xe4) with empty handlers
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0d\01"                         ;; Code section: 1 func
    "\0b\00\06\40\0b"                   ;;   len 11, 0 locals, try void end
    "\d0\01\e4\01\00\00\0b"             ;;   ref.null 1, resume_throw 1 0 [], end
  )
  "legacy exception handling"
)

;; resume_throw_ref (0xe5) under unreachable
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\06\02\60\00\00\5d\00"          ;; Type section: type 0 = ()->(), type 1 = cont 0
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0a\0b\01"                         ;; Code section: 1 func
    "\09\00\06\40\0b"                   ;;   len 9, 0 locals, try void end
    "\00\e5\01\00\0b"                   ;;   unreachable, resume_throw_ref 1 [], end
  )
  "legacy exception handling"
)

;; switch (0xe6)
(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\0d\04"                         ;; Type section: 4 types
    "\60\00\00"                         ;;   type 0 = func () -> ()
    "\5d\00"                            ;;   type 1 = cont 0
    "\60\01\64\01\00"                   ;;   type 2 = func ((ref 1)) -> ()
    "\5d\02"                            ;;   type 3 = cont 2
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\0b"                   ;;   len 10, 0 locals, try void end
    "\d0\03\e6\03\00\0b"                ;;   ref.null 3, switch 3 0, end
  )
  "legacy exception handling"
)


;; Binary format: try-catch, try-catch_all-rethrow, try-delegate, ordering,
;; nesting, and unreachable code with suspend (0xe2)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0b\01"                         ;; Code section: 1 func
    "\09\00\06\40\07\00\0b"             ;;   len 9, 0 locals, try void catch 0 end
    "\e2\00\0b"                         ;;   suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0c\01"                         ;; Code section: 1 func
    "\0a\00\06\40\19\09\00\0b"          ;;   len 10, 0 locals, try void catch_all rethrow 0 end
    "\e2\00\0b"                         ;;   suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\06\40\18\00"                ;;   len 8, 0 locals, try void delegate 0
    "\e2\00\0b"                         ;;   suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\09\01"                         ;; Code section: 1 func
    "\07\00\e2\00"                      ;;   len 7, 0 locals, suspend 0
    "\06\40\0b\0b"                      ;;   try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0c\02"                         ;; Code section: 2 funcs
    "\05\00\06\40\0b\0b"                ;;   func 0: len 5, try void end, end
    "\04\00\e2\00\0b"                   ;;   func 1: len 4, suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0c\02"                         ;; Code section: 2 funcs
    "\04\00\e2\00\0b"                   ;;   func 0: len 4, suspend 0, end
    "\05\00\06\40\0b\0b"                ;;   func 1: len 5, try void end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0b\01"                         ;; Code section: 1 func
    "\09\00\06\40\e2\00\07\00\0b\0b"    ;;   len 9, 0 locals, try void suspend 0 catch 0 end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0b\01"                         ;; Code section: 1 func
    "\09\00\06\40\07\00\e2\00\0b\0b"    ;;   len 9, 0 locals, try void catch 0 suspend 0 end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\06\40\19\e2\00\0b\0b"       ;;   len 8, 0 locals, try void catch_all suspend 0 end, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0d\02"                         ;; Code section: 2 funcs
    "\06\00\00\06\40\0b\0b"             ;;   func 0: len 6, unreachable, try void end, end
    "\04\00\e2\00\0b"                   ;;   func 1: len 4, suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\03\02\00\00"                   ;; Function section: funcs 0, 1 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0d\02"                         ;; Code section: 2 funcs
    "\05\00\06\40\0b\0b"                ;;   func 0: len 5, try void end, end
    "\05\00\00\e2\00\0b"                ;;   func 1: len 5, unreachable, suspend 0, end
  )
  "legacy exception handling"
)

(assert_malformed
  (module binary
    "\00asm" "\01\00\00\00"
    "\01\04\01\60\00\00"                ;; Type section: type 0 = func () -> ()
    "\03\02\01\00"                      ;; Function section: func 0 (type 0)
    "\0d\03\01\00\00"                   ;; Tag section: tag 0 (attribute 0, type 0)
    "\0a\0a\01"                         ;; Code section: 1 func
    "\08\00\00\06\40\0b\e2\00\0b"       ;;   len 8, 0 locals, unreachable, try void end, suspend 0, end
  )
  "legacy exception handling"
)
