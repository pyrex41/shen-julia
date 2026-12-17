(target "sys.shen")

(insert-after bifrost-check-hash hash)
(define bifrost-check-hash
  -> (= (hash [a 1] 97) (hash [a 1.0] 97)))

(insert-after bifrost-check-hashkey hashkey)
(define bifrost-check-hashkey
  -> (= (hashkey 1) (hashkey 1.0)))

(insert-after (call if) bifrost-check-hashkey)
(if (and (bifrost-check-hash) (bifrost-check-hashkey))
    (output "BIFROST-PASS shen-julia ~A~%" (version))
    (simple-error "shen-julia kernel contract failed"))
