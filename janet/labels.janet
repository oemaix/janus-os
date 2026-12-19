# SPDX-License-Identifier: Apache-2.0
# Label assignment and selector matching. docs/07 §11.
# Loaded from janus.janet after the matchers exist.

(def label-protocols @["vless" "vmess" "trojan" "shadowsocks" "hysteria2" "tuic" "anytls"])

(defn label-key-ok? [k]
  (and
    (string? k)
    (nil? (find |(= k $) ["any" "all" "not"]))
    (peg/match ~(sequence
                  (choice "_" (range "AZ") (range "az") (range "\xC2\xEF"))
                  (any (choice "_" "-" (range "09") (range "AZ") (range "az") (range "\x80\xEF")))
                  -1) k)))

(defn label-token-ok? [s]
  (and
    (string? s)
    (not= s "")
    (nil? (string/find " " s))
    (nil? (string/find "\n" s))
    (peg/match ~(sequence (some (choice
                                  (range "AZ") (range "az") (range "09") "-"
                                  (range "\x80\xEF"))) -1) s)))

(defn user-region? [c]
  (and
    (string? c)
    (= (length c) 2)
    (or
      (= c "zz")
      (and (= (c 0) (chr "q")) (>= (c 1) (chr "m")) (<= (c 1) (chr "z")))
      (and (= (c 0) (chr "x")) (>= (c 1) (chr "a")) (<= (c 1) (chr "z"))))))

(defn region-reason [official c]
  (cond
    (not (string? c)) "a region value is a lowercase code"
    (= c "uk") "uk is not a region code. The United Kingdom is gb."
    (= c "eu") "eu is not a region code."
    (or (get official c) (user-region? c)) nil
    (string c " is not an officially assigned or user-assigned region code.")))

(defn duration-ms [text default]
  (def s (if (string? text) text ""))
  (def m (peg/match ~(sequence (number :d+) (capture (choice "ms" "s" "m" "h")) -1) s))
  (if (nil? m)
    default
    (let [n (get m 0) unit (get m 1)]
      (case unit
        "ms" n
        "s" (* n 1000)
        "m" (* n 60000)
        "h" (* n 3600000)
        default))))

# A file that does not parse is missing. json-decode exits unless
# :json-keep is set, and try does not catch that exit (T-0068).
(defn read-json-file [path]
  (when (and (string? path) (not= path "") (os/stat path))
    (def [ok value]
      (with-dyns [:json-keep true]
        (protect (json-decode (slurp path)))))
    (if ok value nil)))

(defn label-defs [model]
  (def raw (or (get model "labels") @{}))
  (def defs @{})
  (eachk k raw (put defs (string k) (get raw k)))
  (unless (get defs "vendor")
    (put defs "vendor" @{"type" "string" "rules" @[]}))
  (unless (get defs "protocol")
    (put defs "protocol" @{"type" "enum" "values" label-protocols "rules" @[]}))
  (unless (get defs "latency")
    (put defs "latency" @{"type" "number" "timeout" "3s" "interval" "25m" "rules" @[]}))
  defs)

(defn official-set [model]
  (def out @{})
  (each c (or (get model "officialRegions") @[])
    (put out (string/ascii-lower (string c)) true))
  out)

(defn vendor-of [node]
  (def manual (at-in node [:labels :vendor]))
  (if (and (string? manual) (not= manual ""))
    manual
    (let [name (or (tag-of node) "")
          slash (string/find "/" name)]
      (if slash (string/slice name 0 slash) "unknown"))))

(defn ipv4-int [s]
  (when (string? s)
    (def parts (string/split "." s))
    (when (= (length parts) 4)
      (var n 0)
      (var ok true)
      (each part parts
        (def v (scan-number part))
        (if (and (number? v) (>= v 0) (<= v 255) (= (string (math/floor v)) part))
          (set n (int/s64 (+ (* n 256) v)))
          (set ok false)))
      (if ok n nil))))

(defn as-int [n]
  (scan-number (string (int/s64 n))))

(defn take-varint-lim [buf i end]
  (var n 0)
  (var shift 0)
  (var j i)
  (var ok false)
  (while (and (< j end) (< shift 64))
    (def b (get buf j))
    (set n (bor n (blshift (band b 127) shift)))
    (set j (+ j 1))
    (set shift (+ shift 7))
    (when (< b 128)
      (set ok true)
      (break)))
  (if ok [n j] nil))

(defn skip-lim [buf i wt end]
  (case wt
    0 (let [pair (take-varint-lim buf i end)]
        (when pair (get pair 1)))
    1 (when (<= (+ i 8) end) (+ i 8))
    2 (let [pair (take-varint-lim buf i end)]
        (when pair
          (def n (get pair 0))
          (def j (get pair 1))
          (when (<= (+ j n) end) (+ j n))))
    5 (when (<= (+ i 4) end) (+ i 4))
    nil))

(defn lower-byte [b]
  (if (and (>= b 65) (<= b 90)) (+ b 32) b))

# A prefix shorter than 8 bits covers more than one first byte (T-0048).
(defn each-slot [first prefix f]
  (cond
    (<= prefix 0) (for slot 0 256 (f slot))
    (>= prefix 8) (f first)
    (let [width (blshift 1 (- 8 prefix))
          mask (band (blshift (- (blshift 1 prefix) 1) (- 8 prefix)) 255)
          base (band first mask)]
      (for off 0 width (f (+ base off))))))

(defn store-prefix [buckets buf at n prefix c0 c1]
  (when (and (>= prefix 0) (<= prefix 128) (<= (+ at n) (length buf)))
    (each-slot (get buf at) prefix (fn [slot]
      (def bucket (get buckets slot))
      (buffer/blit bucket buf (length bucket) at (+ at n))
      (buffer/push bucket prefix c0 c1)))))

(defn entry-code [buf start end]
  (var i start)
  (var c0 nil)
  (var c1 nil)
  (while (< i end)
    (def key (take-varint-lim buf i end))
    (if (nil? key)
      (break)
      (let [tag (get key 0)
            j (get key 1)
            field (brshift tag 3)
            wt (band tag 7)]
        (cond
          (and (= field 1) (= wt 2))
          (let [pair (take-varint-lim buf j end)]
            (if (nil? pair)
              (break)
              (let [n (get pair 0)
                    k (get pair 1)
                    nxt (+ k n)]
                (when (> nxt end) (break))
                (when (and (= n 2) (<= (+ k 2) end))
                  (set c0 (lower-byte (get buf k)))
                  (set c1 (lower-byte (get buf (+ k 1)))))
                (set i nxt))))
          (let [nxt (skip-lim buf j wt end)]
            (if (or (nil? nxt) (<= nxt i)) (break) (set i nxt)))))))
  (if (nil? c0) nil [c0 c1]))

(defn pack-cidr [v4 v6 buf start end c0 c1]
  (var i start)
  (var ip-at nil)
  (var ip-n 0)
  (var prefix 32)
  (while (< i end)
    (def key (take-varint-lim buf i end))
    (if (nil? key)
      (break)
      (let [tag (get key 0)
            j (get key 1)
            field (brshift tag 3)
            wt (band tag 7)]
        (cond
          (and (= field 1) (= wt 2))
          (let [pair (take-varint-lim buf j end)]
            (if (nil? pair)
              (break)
              (let [n (get pair 0)
                    k (get pair 1)
                    nxt (+ k n)]
                (if (> nxt end)
                  (break)
                  (do
                    (set ip-at k)
                    (set ip-n n)
                    (set i nxt))))))
          (and (= field 2) (= wt 0))
          (let [pair (take-varint-lim buf j end)]
            (if (nil? pair)
              (break)
              (do
                (set prefix (get pair 0))
                (set i (get pair 1)))))
          (let [nxt (skip-lim buf j wt end)]
            (if (or (nil? nxt) (<= nxt i)) (break) (set i nxt)))))))
  (cond
    (= ip-n 4) (store-prefix v4 buf ip-at 4 prefix c0 c1)
    (= ip-n 16) (store-prefix v6 buf ip-at 16 prefix c0 c1)))

(defn pack-entry [v4 v6 buf start end c0 c1]
  (var i start)
  (while (< i end)
    (def key (take-varint-lim buf i end))
    (if (nil? key)
      (break)
      (let [tag (get key 0)
            j (get key 1)
            field (brshift tag 3)
            wt (band tag 7)]
        (cond
          (and (= field 2) (= wt 2))
          (let [pair (take-varint-lim buf j end)]
            (if (nil? pair)
              (break)
              (let [n (get pair 0)
                    k (get pair 1)
                    nxt (+ k n)]
                (if (> nxt end)
                  (break)
                  (do
                    (pack-cidr v4 v6 buf k nxt c0 c1)
                    (set i nxt))))))
          (let [nxt (skip-lim buf j wt end)]
            (if (or (nil? nxt) (<= nxt i)) (break) (set i nxt))))))))

(defn empty-pack []
  (def buckets @[])
  (for _ 0 256 (array/push buckets @""))
  buckets)

(defn freeze-pack [buckets]
  (for i 0 256
    (put buckets i (string (get buckets i))))
  buckets)

# One Janet value per prefix is hundreds of MiB (T-0048). A record is
# the address, one prefix byte, and two country bytes. Buckets are frozen
# to exact strings. The slurped file is collected before the table is kept.
(defn load-geoip [path]
  (def v4 (empty-pack))
  (def v6 (empty-pack))
  (when (and (string? path) (os/stat path))
    (def buf (slurp path))
    (def end (length buf))
    (var i 0)
    (while (< i end)
      (def key (take-varint-lim buf i end))
      (if (nil? key)
        (break)
        (let [tag (get key 0)
              j (get key 1)
              field (brshift tag 3)
              wt (band tag 7)]
          (cond
            (and (= field 1) (= wt 2))
            (let [pair (take-varint-lim buf j end)]
              (if (or (nil? pair) (> (+ (get pair 1) (get pair 0)) end))
                (break)
                (let [k (get pair 1)
                      entry-end (+ k (get pair 0))
                      code (entry-code buf k entry-end)]
                  (when code
                    (pack-entry v4 v6 buf k entry-end (get code 0) (get code 1)))
                  (set i entry-end))))
            (let [nxt (skip-lim buf j wt end)]
              (if (or (nil? nxt) (<= nxt i)) (break) (set i nxt))))))))
  (freeze-pack v4)
  (freeze-pack v6)
  (gccollect)
  @{:v4 v4 :v6 v6})

(var geoip-memo @{:path nil :buckets nil})

(defn geoip-buckets [path]
  (when (not= (geoip-memo :path) path)
    (put geoip-memo :path path)
    (put geoip-memo :buckets (load-geoip path)))
  (geoip-memo :buckets))

(defn cidr-hit? [ip prefix network]
  (def a (int/s64 ip))
  (def b (int/s64 network))
  (if (or (<= prefix 0) (> prefix 32))
    (<= prefix 0)
    (= (brshift a (- 32 prefix)) (brshift b (- 32 prefix)))))

(defn bits-hit? [addr network prefix]
  (def ab (bytes addr))
  (def nb (bytes network))
  (cond
    (<= prefix 0) true
    (> prefix (* (length ab) 8)) false
    (do
      (var left prefix)
      (var i 0)
      (var ok true)
      (while (and ok (> left 0))
        (def take (min 8 left))
        (def mask (brshift 255 (- 8 take)))
        (when (not= (band (get ab i) mask) (band (get nb i) mask))
          (set ok false))
        (set left (- left take))
        (++ i))
      ok)))

(defn hex-group [g]
  (when (and (string? g)
             (peg/match ~(sequence (between 1 4 (choice (range "09") (range "af") (range "AF"))) -1) g))
    (scan-number (string "0x" g))))

(defn split-groups [text]
  (if (= text "")
    @[]
    (do
      (def out @[])
      (var ok true)
      (each g (string/split ":" text)
        (if (string/find "." g)
          (let [v (ipv4-int g)]
            (if v
              (do
                (array/push out (brshift (int/s64 v) 16))
                (array/push out (band (int/s64 v) 0xffff)))
              (set ok false)))
          (let [n (hex-group g)]
            (if (number? n)
              (array/push out n)
              (set ok false)))))
      (if ok out nil))))

(defn groups-to-bytes [groups]
  (def b (buffer/new 16))
  (each n groups
    (def w (int/s64 n))
    (buffer/push b (as-int (brshift w 8)) (as-int (band w 255))))
  (string b))

(defn ipv6-bytes [s]
  (when (and (string? s) (not= s "") (nil? (string/find "%" s)) (nil? (string/find "/" s)))
    (def parts (string/split "::" s))
    (when (<= (length parts) 2)
      (def left (split-groups (get parts 0)))
      (def right (if (= (length parts) 2) (split-groups (get parts 1)) @[]))
      (when (and left right)
        (def missing (- 8 (+ (length left) (length right))))
        (when (if (= (length parts) 1) (= missing 0) (>= missing 1))
          (def all @[])
          (each n left (array/push all n))
          (for _ 0 missing (array/push all 0))
          (each n right (array/push all n))
          (groups-to-bytes all))))))

(defn v4-mapped [raw]
  (def b (bytes raw))
  (var zero true)
  (var i 0)
  (while (and zero (< i 10))
    (when (not= (get b i) 0) (set zero false))
    (++ i))
  (when (and zero (= (get b 10) 255) (= (get b 11) 255))
    (string (get b 12) "." (get b 13) "." (get b 14) "." (get b 15))))

(defn code-at [bucket i]
  (string/from-bytes (get bucket i) (get bucket (+ i 1))))

(defn scan-v4 [bucket ip]
  (def n (length bucket))
  (var i 0)
  (var found nil)
  (var best -1)
  (while (< i n)
    (def network (int/s64 (+ (* (get bucket i) 16777216)
                             (* (get bucket (+ i 1)) 65536)
                             (* (get bucket (+ i 2)) 256)
                             (get bucket (+ i 3)))))
    (def prefix (get bucket (+ i 4)))
    (when (and (cidr-hit? ip prefix network) (> prefix best))
      (set best prefix)
      (set found (code-at bucket (+ i 5))))
    (set i (+ i 7)))
  found)

(defn bits-hit-at? [addr buf at prefix]
  (def ab (bytes addr))
  (cond
    (<= prefix 0) true
    (> prefix 128) false
    (do
      (var left prefix)
      (var i 0)
      (var ok true)
      (while (and ok (> left 0))
        (def take (min 8 left))
        (def mask (brshift 255 (- 8 take)))
        (when (not= (band (get ab i) mask) (band (get buf (+ at i)) mask))
          (set ok false))
        (set left (- left take))
        (++ i))
      ok)))

(defn scan-v6 [bucket raw]
  (def n (length bucket))
  (var i 0)
  (var found nil)
  (var best -1)
  (while (< i n)
    (def prefix (get bucket (+ i 16)))
    (when (and (bits-hit-at? raw bucket i prefix) (> prefix best))
      (set best prefix)
      (set found (code-at bucket (+ i 17))))
    (set i (+ i 19)))
  found)

(defn geoip-lookup [path ip]
  (def data (geoip-buckets path))
  (def v4 (ipv4-int ip))
  (if v4
    (scan-v4 (get (data :v4) (as-int (band (brshift v4 24) 255))) v4)
    (let [raw (ipv6-bytes ip)
          mapped (if raw (v4-mapped raw) nil)]
      (cond
        mapped (geoip-lookup path mapped)
        raw (scan-v6 (get (data :v6) (get (bytes raw) 0)) raw)
        nil))))

(defn dns-name? [host]
  (and
    (string? host)
    (peg/match ~(sequence
                  (sequence
                    (choice (range "09") (range "AZ") (range "az"))
                    (any (choice (range "09") (range "AZ") (range "az") "-")))
                  (any (sequence
                         "."
                         (sequence
                           (choice (range "09") (range "AZ") (range "az"))
                           (any (choice (range "09") (range "AZ") (range "az") "-")))))
                  (opt ".")
                  -1) host)))

(defn first-ip [text]
  (var v4 nil)
  (var v6 nil)
  (each line (string/split "\n" (string/trim (string text)))
    (def ip (first (string/split " " (string/trim line))))
    (cond
      (and (nil? v4) (ipv4-int ip)) (set v4 ip)
      (and (nil? v6) (ipv6-bytes ip)) (set v6 ip)))
  (or v4 v6))

# os/execute accepts a file or a stream. :pipe is only valid for os/spawn,
# and the refresh render dies on that keyword (T-0036).
# A missing resolver throws from os/spawn. That is a failed lookup (T-0046).
(defn command-out [argv]
  (def err (file/open "/dev/null" :w))
  (def proc
    (try
      (os/spawn argv :p {:out :pipe :err err})
      ([_] nil)))
  (if (nil? proc)
    (do
      (:close err)
      @{:exit 127 :out ""})
    (do
      (def buf (:read (proc :out) :all))
      (:close (proc :out))
      (:close err)
      @{:exit (os/proc-wait proc) :out (if buf (string buf) "")})))

(defn dig-out [dig host qtype]
  (def res (command-out [dig "+short" "+time=2" "+tries=1" host qtype]))
  (when (= (res :exit) 0)
    (first-ip (or (res :out) ""))))

(defn resolve-name [host]
  (when (dns-name? host)
    (def dig (os/getenv "JANUS_DIG"))
    (if dig
      (or (dig-out dig host "A") (dig-out dig host "AAAA"))
      (let [res (command-out ["getent" "hosts" host])]
        (when (= (res :exit) 0)
          (first-ip (or (res :out) "")))))))

(defn host-text [s]
  (if (and (string? s)
           (> (length s) 2)
           (= (string/slice s 0 1) "[")
           (= (string/slice s (- (length s) 1)) "]"))
    (string/slice s 1 (- (length s) 1))
    (if (string? s) s "")))

(defn node-address [node]
  (def server (host-text (or (at node :server) "")))
  (cond
    (ipv4-int server) server
    (ipv6-bytes server) server
    (dyn :label-resolve) (resolve-name server)
    nil))

(defn name-hit? [kind pattern fold text]
  (def compiled (compile-matcher kind pattern (if (nil? fold) true fold)))
  (matcher-hit? compiled text))

(defn check-manual [defs key value]
  (def spelled (if (label-key-ok? key) nil "bad key"))
  (when spelled (die (string "janus: label " key " " spelled)))
  (def spec (get defs key))
  (unless spec (die (string "janus: label " key " has no declaration")))
  (def ty (get spec "type"))
  (cond
    (= key "protocol") (die "janus: labels.protocol fails evaluation")
    (= ty "empty")
    (unless (= value key) (die (string "janus: " key " must be the key written again")))
    (= ty "bool")
    (unless (or (true? value) (false? value)) (die (string "janus: " key " must be true or false")))
    (= ty "number")
    (unless (number? value) (die (string "janus: " key " must be a number")))
    (= ty "string")
    (unless (label-token-ok? value) (die (string "janus: " key " is not a label token")))
    (= ty "enum")
    (unless (and (label-token-ok? value) (find |(= value $) (or (get spec "values") @[])))
      (die (string "janus: " key " is not in values")))
    (= ty "region")
    (let [why (region-reason (dyn :official-regions) value)]
      (when why (die (string "janus: " key " " why))))
    (die (string "janus: " key " has no type"))))

(defn rule-sets [node rule spec official geo-path]
  (def match (or (get rule "match") @{}))
  (def kind (get match "kind"))
  (def ty (get spec "type"))
  (def name (or (tag-of node) ""))
  (cond
    (= kind "query") (die "janus: kind query is not accepted")
    (= kind "http")
    (let [key (dyn :rule-key)
          probes (or (dyn :http-probes) @{})
          row (or (get probes key) @{})]
      (when (get row name) (dyn :rule-key)))
    (= kind "geoip")
    (let [addr (node-address node)
          code (if addr (geoip-lookup geo-path addr) nil)
          countries (or (get match "countries") @[])]
      (when (and code (get official code) (or (empty? countries) (find |(= code $) countries)))
        code))
    (or (= kind "regex") (= kind "glob") (= kind "peg"))
    (when (name-hit? kind (or (get match "pattern") "") (get match "caseInsensitive") name)
      (if (= ty "empty") (dyn :rule-key) (get rule "value")))
    nil))

(defn apply-rules [node spec key official geo-path]
  (var found nil)
  (each rule (or (get spec "rules") @[])
    (when (nil? found)
      (setdyn :rule-key key)
      (set found (rule-sets node rule spec official geo-path))))
  found)

(defn node-labels [model node defs official samples geo-path]
  (def out @{})
  (def manual (or (at node :labels) @{}))
  (eachk k manual
    (check-manual defs (string k) (get manual k)))
  (put out "vendor" (vendor-of node))
  (put out "protocol" (or (at node :protocol) ""))
  (def timeout (duration-ms (get (get defs "latency") "timeout") 3000))
  (def sample (get samples (or (tag-of node) "")))
  (put out "latency" (if (number? sample) sample timeout))
  (eachk key defs
    (def name (string key))
    (unless (find |(= name $) ["vendor" "protocol" "latency"])
      (def spec (get defs key))
      (def written (get manual name))
      (def value
        (if (not (nil? written))
          written
          (apply-rules node spec name official geo-path)))
      (when (not (nil? value))
        (put out name value))))
  out)

(defn canon [v]
  (cond
    (string? v) (string "s:" v)
    (number? v) (string "n:" v)
    (true? v) "t"
    (false? v) "f"
    (nil? v) "z"
    (indexed? v) (string "l:" (string/join (sorted (map canon v)) ","))
    (dictionary? v)
    (let [ks (sorted (map string (keys v)))]
      (string "m:" (string/join (map |(string (canon $) "=" (canon (get v $))) ks) ",")))
    (string "u:" (string v))))

(defn fnv32 [s]
  (var h (int/s64 2166136261))
  (each b (bytes s)
    (set h (bxor h b))
    (set h (band (* h 16777619) (int/s64 0xffffffff))))
  h)

(defn hex8 [n]
  (string/format "%08x" (int/s64 n)))

(defn selector-tag-of [sel]
  (string "sel-" (hex8 (fnv32 (canon sel))) (hex8 (fnv32 (string "\x00" (canon sel))))))

(defn present? [labels key]
  (not (nil? (get labels key))))

(defn token-list [value]
  (cond
    (string? value) @[value]
    (indexed? value) value
    nil))

(defn match-tokens? [have items]
  (var hit false)
  (each item items
    (when (= have item) (set hit true)))
  hit)

(defn not-constraint? [constraint]
  (and
    (dictionary? constraint)
    (= (length (keys constraint)) 1)
    (not (nil? (get constraint "not")))))

(defn match-constraint? [ty key value constraint official]
  (cond
    (nil? value) false
    (not-constraint? constraint)
    (not (match-constraint? ty key value (get constraint "not") official))
    (= ty "empty") (= value key)
    (= ty "bool") (= value constraint)
    (= ty "number")
    (let [below (get constraint "below")
          above (get constraint "above")
          equal (get constraint "equal")]
      (cond
        (number? below) (< value below)
        (number? above) (> value above)
        (number? equal) (= value equal)
        false))
    (and (dictionary? constraint) (get constraint "kind"))
    (name-hit? (get constraint "kind") (or (get constraint "pattern") "") (get constraint "caseInsensitive") (string value))
    (let [items (token-list constraint)]
      (and items (match-tokens? value items)))))

(defn combinator-name? [name]
  (or (= name "any") (= name "all") (= name "not")))

(defn selector-match? [sel labels defs official]
  (def names (map string (keys sel)))
  (def combs (filter combinator-name? names))
  (cond
    (empty? names) true
    (and (not (empty? combs)) (not= (length names) 1))
    (die "janus: a selector mixes a combinator with a key constraint")
    (= (first names) "any")
    (do
      (var hit false)
      (each item (or (get sel "any") @[])
        (when (selector-match? item labels defs official) (set hit true)))
      hit)
    (= (first names) "all")
    (do
      (var hit true)
      (each item (or (get sel "all") @[])
        (when (not (selector-match? item labels defs official)) (set hit false)))
      hit)
    (= (first names) "not")
    (not (selector-match? (or (get sel "not") @{}) labels defs official))
    (do
      (var hit true)
      (each name names
        (def spec (get defs name))
        (unless spec (die (string "janus: selector names " name ", which has no declaration")))
        (def value (get labels name))
        (when (or (nil? value) (not (match-constraint? (get spec "type") name value (get sel name) official)))
          (set hit false)))
      hit)))

(defn selector-members [sel labeled defs official]
  (def out @[])
  (each row labeled
    (when (selector-match? sel (get row "labels") defs official)
      (array/push out (get row "name"))))
  (sorted out))

(defn check-selector [sel defs official]
  (def names (map string (keys sel)))
  (def combs (filter combinator-name? names))
  (cond
    (and (not (empty? combs)) (not= (length names) 1))
    (die "janus: a selector mixes a combinator with a key constraint")
    (or (= (first names) "any") (= (first names) "all"))
    (each item (or (get sel (first names)) @[])
      (check-selector item defs official))
    (= (first names) "not")
    (check-selector (or (get sel "not") @{}) defs official)
    (each name names
      (def spec (get defs name))
      (unless spec (die (string "janus: selector names " name ", which has no declaration")))
      (def constraint (get sel name))
      (def ty (get spec "type"))
      (cond
        (= ty "region")
        (let [items (token-list (if (and (dictionary? constraint) (get constraint "not")) (get constraint "not") constraint))]
          (when items
            (each item items
              (def why (region-reason official item))
              (when why (die (string "janus: region " why))))))
        (= ty "enum")
        (let [items (token-list (if (and (dictionary? constraint) (get constraint "not")) (get constraint "not") constraint))]
          (when items
            (each item items
              (unless (find |(= item $) (or (get spec "values") @[]))
                (die (string "janus: " name " is not in values"))))))
        (= ty "empty")
        (unless (= constraint name)
          (die (string "janus: " name " must be the key written again")))))))

(defn urltest-of [tag members]
  @{:type "urltest" :tag tag :outbounds members
    :url "https://www.gstatic.com/generate_204" :interval "5m" :tolerance 50})

(defn register-selector [ctx sel where]
  (check-selector sel (ctx :defs) (ctx :official))
  (def key (canon sel))
  (def cached (get (ctx :tags) key))
  (if cached
    cached
    (let [members (selector-members sel (ctx :labeled) (ctx :defs) (ctx :official))
          tag (selector-tag-of sel)]
      (if (empty? members)
        (do
          (unless (get (ctx :warned) key)
            (eprint (string "janus: " where " is empty; using direct"))
            (put (ctx :warned) key true))
          "direct")
        (do
          (put (ctx :tags) key tag)
          (array/push (ctx :sing) (urltest-of tag members))
          (array/push (ctx :xray) @{:tag tag :selector members :strategy @{:type "leastPing"}})
          (each m members (array/push (ctx :observed) m))
          tag)))))

(defn resolve-target [ctx target where]
  (cond
    (or (nil? target) (and (dictionary? target) (empty? (keys target))))
    (register-selector ctx @{} where)
    (or (= target "direct") (= target "block")) target
    (dictionary? target) (register-selector ctx target where)
    (string? target) (die (string "janus: " where " '" target "' is not direct, block, or a selector."))
    (die (string "janus: " where " is not direct, block, or a selector."))))

(defn resolve-failover [ctx entries where]
  (var chosen nil)
  (each entry entries
    (when (nil? chosen)
      (cond
        (or (= entry "direct") (= entry "block")) (set chosen entry)
        (dictionary? entry)
        (let [members (selector-members entry (ctx :labeled) (ctx :defs) (ctx :official))]
          (when (not (empty? members))
            (set chosen (register-selector ctx entry where))))
        (die (string "janus: " where " is not a selector, direct, or block.")))))
  (if chosen
    chosen
    (do
      (eprint (string "janus: " where " failover is empty; using direct"))
      "direct")))

(defn resolve-rule [ctx rule where]
  (def target (get rule "target"))
  (def labels (get rule "labels"))
  (def fail (get rule "failover"))
  (def count
    (+ (if target 1 0) (if labels 1 0) (if fail 1 0)))
  (when (not= count 1)
    (die (string "janus: " where " needs exactly one of target, labels, or failover.")))
  (cond
    target
    (if (or (= target "direct") (= target "block"))
      target
      (die (string "janus: " where " target is not direct or block.")))
    labels (resolve-target ctx labels where)
    (resolve-failover ctx fail where)))

(defn copy-rule [rule target]
  (def copy @{})
  (eachk k rule (put copy k (get rule k)))
  (put copy "target" target)
  copy)

(defn resolved-rules [ctx rules prefix]
  (def out @[])
  (var i 0)
  (each rule rules
    (array/push out (copy-rule rule (resolve-rule ctx rule (string prefix (string i)))))
    (++ i))
  out)

(defn resolve-view [ctx view]
  (def copy @{})
  (eachk k view (put copy k (get view k)))
  (def name (or (get view "name") "router"))
  (put copy "rules" (resolved-rules ctx (or (get view "rules") @[]) (string name " rule ")))
  (put copy "defaultTarget" (resolve-target ctx (or (get view "defaultTarget") (get ctx :fallback)) (string "defaultTarget " name)))
  copy)

(defn label-context [model nodes]
  (def defs (label-defs model))
  (def official (official-set model))
  (setdyn :official-regions official)
  (def samples (or (read-json-file (dyn :latency-path)) @{}))
  (setdyn :http-probes (or (read-json-file (dyn :probes-path)) @{}))
  (def geo-path (or (dyn :geoip-path) (get model "nodeGeoip")))
  (def labeled @[])
  (each node nodes
    (array/push labeled @{
      "name" (tag-of node)
      "labels" (node-labels model node defs official samples geo-path)}))
  (def ctx @{
    :defs defs
    :official official
    :labeled labeled
    :tags @{}
    :warned @{}
    :sing @[]
    :xray @[]
    :observed @[]
    :fallback (get model "defaultTarget")})
  ctx)

(defn label-document [ctx]
  (def out @{})
  (each row (ctx :labeled)
    (put out (get row "name") (get row "labels")))
  out)

(defn tcp-argv [host port timeout-ms]
  (def p (if (number? port) port (scan-number (string port))))
  (def whole (if (number? timeout-ms) (string (max 1 (div (+ timeout-ms 999) 1000))) nil))
  (when (and whole
             (string? host)
             (not= host "")
             (nil? (string/find "\n" host))
             (nil? (string/find "\0" host))
             (number? p)
             (= p (math/floor p))
             (>= p 1)
             (<= p 65535))
    ["timeout" whole "bash" "-c" "echo >/dev/tcp/\"$1\"/\"$2\"" "_" host (string (math/floor p))]))

(defn tcp-sample [host port timeout-ms]
  (def argv (tcp-argv host port timeout-ms))
  (when argv
    (def start (os/clock))
    (def res (command-out argv))
    (when (= (res :exit) 0)
      (math/floor (* 1000 (- (os/clock) start))))))

(defn hex-token [n]
  (string/join (map |(string/format "%02x" $) (os/cryptorand n)) ""))

# 20000–32767 stays below the ephemeral range. A source port in
# 32768–60999 otherwise lands on another worker's listen port (T-0101).
(def probe-port-base 20000)
(def probe-port-span 12768)

(defn random-port []
  (def raw (os/cryptorand 2))
  (+ probe-port-base (mod (+ (* (get raw 0) 256) (get raw 1)) probe-port-span)))

# This file is compiled before outbound-for-node exists. The environment
# then stores that defn as a slot. Calling the slot returns nil, the
# probe config has no outbound, and every node is stored as the timeout.
# Call the function in :value (T-0083).
(defn env-fn [name]
  (get (get (curenv) name) :value))

# The engine dials a hostname through default_domain_resolver, which is the
# first bootstrap address. A probe with no DNS never starts that dial (T-0083).
(defn probe-config [engine node port user pass bootstrap]
  (if (= engine "xray")
    (let [ob ((env-fn 'xray-outbound) node)]
      @{:inbounds @[@{:listen "127.0.0.1" :port port :protocol "socks"
                      :settings @{:auth "password" :accounts @[@{:user user :pass pass}] :udp false}}]
        :outbounds @[ob]})
    (let [ob ((env-fn 'outbound-for-node) node)
          cfg @{:log @{:level "warn"}
                :inbounds @[@{:type "socks" :tag "in" :listen "127.0.0.1" :listen_port port
                              :users @[@{:username user :password pass}]}]
                :outbounds @[ob @{:type "direct" :tag "direct" :routing_mark 74}]
                :route @{:final (tag-of node)}}]
      (when bootstrap
        (put cfg :dns @{:servers @[@{:type "udp" :tag "probe-dns" :server bootstrap :detour "direct"}]
                        :final "probe-dns"
                        :strategy "prefer_ipv4"})
        (put-in cfg [:route :default_domain_resolver] "probe-dns"))
      cfg)))

(defn ensure-probe-dir []
  (unless (os/stat "/var/lib/janus/engine")
    (os/mkdir "/var/lib/janus/engine"))
  (def dir "/var/lib/janus/engine/probe")
  (unless (os/stat dir) (os/mkdir dir))
  (os/chmod dir 8r700)
  dir)

# echo writes 0x0A. sing-box reads that byte as a SOCKS version and logs
# invalid argument (T-0101). Open the socket and write nothing. The remote
# TCP precheck still uses echo, because that byte is unused there.
(defn port-open-argv [port]
  (def p (if (number? port) port (scan-number (string port))))
  (when (and (number? p)
             (= p (math/floor p))
             (>= p 1)
             (<= p 65535))
    ["timeout" "1" "bash" "-c" "exec 3<>/dev/tcp/127.0.0.1/\"$1\"" "_" (string (math/floor p))]))

(defn port-open? [port]
  (def argv (port-open-argv port))
  (when argv
    (= ((command-out argv) :exit) 0)))

(defn proc-running? [proc]
  (def path (string "/proc/" (proc :pid) "/stat"))
  (if (not (os/stat path))
    false
    (let [text (slurp path)
          close (string/find ")" text)]
      (and close (not= (string/slice text (+ close 2) (+ close 3)) "Z")))))

(defn stop-proc [proc]
  (try (os/proc-kill proc) ([_] nil))
  (try (os/proc-wait proc) ([_] nil)))

(defn wait-port [port proc]
  (var i 0)
  (var open false)
  (while (< i 30)
    (unless (proc-running? proc) (break))
    (when (port-open? port) (set open true) (break))
    (os/sleep 0.1)
    (++ i))
  (and open (proc-running? proc)))

(def latency-url "https://www.gstatic.com/generate_204")

(defn read-tail [path limit]
  (if (not (os/stat path))
    ""
    (let [text (string (slurp path))
          len (length text)]
      (string/trim (string/slice text (max 0 (- len limit)))))))

# stderr goes to a file. An unread :pipe fills and the probe blocks (T-0037).
(defn spawn-captured [argv err-path]
  (def err (file/open err-path :a))
  (def proc
    (try
      (os/spawn argv :p {:out :pipe :err err})
      ([_] nil)))
  (if (nil? proc)
    (do (:close err) nil)
    (do
      (def buf (:read (proc :out) :all))
      (:close (proc :out))
      (:close err)
      @{:exit (os/proc-wait proc) :out (if buf (string buf) "")})))

# sing-box and xray both print the Go bind error when the kernel rejects
# the bind. Only that collision keeps the previous sample. A rejected
# config still stores the timeout (T-0084, T-0101).
(defn readiness-failure [tail]
  (def text (if (string? tail) tail ""))
  (if (not (nil? (string/find "address already in use" text)))
    @{:kind :listen :detail text}
    @{:kind :harness
      :detail (if (= text "") "probe engine did not listen" text)}))

# /proc/net/tcp stores 127.0.0.1 as 0100007F and LISTEN as 0A.
# xray 26 sets SO_REUSEPORT, so a second process listens and writes
# nothing. More than one LISTEN row is the bind failure (T-0101).
# slurp returns a buffer, and string? is false for it (T-0103).
(defn tcp-fields [line]
  (def out @[])
  (each part (string/split " " line)
    (when (not= part "") (array/push out part)))
  out)

(defn loopback-listen? [local port]
  (def p (if (number? port) port (scan-number (string port))))
  (and (number? p)
       (= p (math/floor p))
       (= local (string "0100007F:" (string/format "%04X" (math/floor p))))))

(defn tcp-text [text]
  (cond
    (string? text) text
    (buffer? text) (string text)
    ""))

(defn count-loopback-listeners [text port]
  (var n 0)
  (each line (string/split "\n" (tcp-text text))
    (def fields (tcp-fields line))
    (when (and (>= (length fields) 4)
               (= (get fields 3) "0A")
               (loopback-listen? (get fields 1) port))
      (++ n)))
  n)

(defn shared-listen [text port]
  (when (> (count-loopback-listeners text port) 1)
    @{:kind :listen :detail "bind: address already in use"}))

(defn proc-tcp []
  (if (os/stat "/proc/net/tcp") (string (slurp "/proc/net/tcp")) ""))

(defn http-exchange [engine node url timeout-ms port bootstrap]
  (def dir (ensure-probe-dir))
  (def path (string dir "/" port ".json"))
  (def logf (string path ".log"))
  (def user (hex-token 9))
  (def pass (hex-token 9))
  (defer (do
           (when (os/stat path) (os/rm path))
           (when (os/stat logf) (os/rm logf)))
    (spit path (json-encode (probe-config engine node port user pass bootstrap)))
    (os/chmod path 8r600)
    (def args (if (= engine "xray") @["xray" "run" "-c" path] @["sing-box" "run" "-c" path]))
    (def log (file/open logf :w))
    (def proc
      (try
        (os/spawn args :p {:out log :err log})
        ([_] nil)))
    (:close log)
    (if (nil? proc)
      @{:kind :harness :detail "probe engine did not start"}
      (defer (stop-proc proc)
        (if (not (wait-port port proc))
          (readiness-failure (read-tail logf 400))
          (let [shared (shared-listen (proc-tcp) port)]
            (if shared
              shared
              (let [sec (string (max 1 (div (+ timeout-ms 999) 1000)))
                res (spawn-captured ["curl" "-sS" "-o" "/dev/null" "-w" "%{http_code} %{time_total}"
                                     "--max-time" sec
                                     "-x" (string "socks5h://" user ":" pass "@127.0.0.1:" port) url]
                                    logf)]
            (if (nil? res)
              @{:kind :harness :detail "curl did not start"}
              (let [parts (string/split " " (string/trim (string (or (res :out) ""))))
                    status (scan-number (or (get parts 0) ""))
                    seconds (scan-number (or (get parts 1) ""))
                    ms (when (number? seconds) (math/floor (* seconds 1000)))
                    tail (read-tail logf 400)]
                (cond
                  (not (number? status))
                  @{:kind :harness :detail (if (= tail "") "curl produced no status" tail)}
                  (and (>= status 200) (<= status 299) (number? ms))
                  @{:kind :ok :status status :ms ms}
                  (and (>= status 200) (<= status 299))
                  @{:kind :harness :detail "time did not parse"}
                  @{:kind :probe :status status :ms ms
                    :detail (when (= status 0) (if (= tail "") nil tail))})))))))))))

(defn http-status [engine node url timeout-ms port bootstrap]
  (def ex (http-exchange engine node url timeout-ms port bootstrap))
  (when (and ex (not= (get ex :kind) :harness)) (get ex :status)))

# 2xx stores the HTTPS time. 204 counts. Anything else stores the timeout
# over the previous sample (T-0078). The TCP handshake is not this number.
(defn latency-result [status ms timeout-ms]
  (if (and (number? status)
           (>= status 200)
           (<= status 299)
           (number? ms)
           (>= ms 0))
    (math/floor ms)
    timeout-ms))

(defn record-latency [table name status ms timeout-ms]
  (put table name (latency-result status ms timeout-ms)))

(defn listen-failure? [ex]
  (and ex (= (get ex :kind) :listen)))

# A bind failure leaves the previous sample (T-0101). Every other
# outcome still stores the timeout (ADR-0030).
(defn apply-sample [table name ex timeout-ms]
  (unless (listen-failure? ex)
    (record-latency table name
      (when ex (get ex :status))
      (when ex (get ex :ms))
      timeout-ms)))

(defn probe-note [name text]
  (def flat (string/replace-all "\n" " " (string text)))
  (def shown (if (> (length flat) 240) (string (string/slice flat 0 240) "...") flat))
  (eprint (string "janus: probe " name ": " shown)))

(defn probe-bootstrap [model]
  (def dns (or (get model "dns") @{}))
  (one-address "bootstrap" (bootstrap-ips dns)))

(defn table-copy [value]
  (def copy @{})
  (eachk k value (put copy k (in value k)))
  copy)

(defn text-set? [value]
  (and (string? value) (not= value "")))

# Dial the resolved address. A hostname that was the only TLS name, or
# the only transport host, stays that name (T-0083).
# A set TLS name is the live host and the live gRPC authority. Filling
# the empty host with the server hostname makes a different handshake
# (T-0099). sing-box websocket is the exception: an empty Host is the
# dial address, and this probe dials the IP.
(defn fill-probe-host? [engine typ tls-on tls-name]
  (cond
    (and tls-on (find |(= typ $) ["http" "h2"])) false
    (and (= engine "sing-box") (find |(= typ $) ["ws" "websocket"])) true
    tls-name false
    true))

(defn node-with-server [node server &opt engine]
  (def copy @{})
  (eachk k node
    (put copy k (in node k)))
  (def host (at node :server))
  (put copy :server server)
  (when (and (text-set? host) (not (ip-literal? host)))
    (def tls (at node :tls))
    (def tls-on (and tls (at tls :enable)))
    (when (and tls-on (not (text-set? (at tls :serverName))))
      (def tls-copy (table-copy tls))
      (put tls-copy :serverName host)
      (put copy :tls tls-copy))
    (def transport (at node :transport))
    (def typ (when transport (at transport :type)))
    (def tls-name (and tls-on (text-set? (at tls :serverName))))
    (when (and typ (not (text-set? (at transport :host))) (fill-probe-host? engine typ tls-on tls-name))
      (def transport-copy (table-copy transport))
      (put transport-copy :host host)
      (put copy :transport transport-copy)))
  copy)

# An address is already dialable. Every name in a pass is resolved
# before any probe tunnel opens. One curl process reuses one DoH
# connection. The preset addresses pin the certificate name, so the
# handshake goes to that IP and the name matches the certificate.
# The query is RFC 8484. AliDNS /dns-query expects dns=, and Yandex
# speaks only that wire format (T-0205). A body that is not a DNS
# message is no address. json-decode of that body exits the probe.
# --fail-early stops the process on the first failed transfer.
# A name with no address is then dig, still before any tunnel.
# A name is not looked up again inside the worker.
# resolv.conf has no WAN DNS (T-0083, T-0192).
(def doh-mark "\n--JANUS-DOH--\n")
(def doh-write "\\n--JANUS-DOH--\\n")
(def b64url-tab "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

# docs/21 §4. The certificate is for the name, not the address.
(def doh-pins
  {"223.5.5.5" "dns.alidns.com"
   "223.6.6.6" "dns.alidns.com"
   "77.88.8.8" "common.dot.dns.yandex.net"
   "77.88.8.1" "common.dot.dns.yandex.net"})

(defn doh-pin [bootstrap]
  (when (string? bootstrap) (get doh-pins bootstrap)))

(defn doh-base [bootstrap]
  (def pin (doh-pin bootstrap))
  (cond
    pin (string "https://" pin "/dns-query")
    (string/find ":" bootstrap) (string "https://[" bootstrap "]/dns-query")
    (string "https://" bootstrap "/dns-query")))

(defn b64url [raw]
  (def bs (bytes raw))
  (def n (length bs))
  (def out @"")
  (var i 0)
  (while (< i n)
    (def a (in bs i))
    (def b (if (< (+ i 1) n) (in bs (+ i 1)) 0))
    (def c (if (< (+ i 2) n) (in bs (+ i 2)) 0))
    (buffer/push out (b64url-tab (brshift a 2)))
    (buffer/push out (b64url-tab (bor (blshift (band a 3) 4) (brshift b 4))))
    (when (< (+ i 1) n)
      (buffer/push out (b64url-tab (bor (blshift (band b 15) 2) (brshift c 6)))))
    (when (< (+ i 2) n)
      (buffer/push out (b64url-tab (band c 63))))
    (+= i 3))
  (string out))

(defn dns-encode-name [host]
  (when (and (string? host) (not= host ""))
    (def text (if (= (in host (- (length host) 1)) 46)
                (string/slice host 0 (- (length host) 1))
                host))
    (when (not= text "")
      (def labels (string/split "." text))
      (def out @"")
      (var total 1)
      (var ok (> (length labels) 0))
      (each label labels
        (def n (length label))
        (if (or (= n 0) (> n 63) (> (+ total n 1) 255))
          (set ok false)
          (do
            (buffer/push out n)
            (buffer/push-string out label)
            (+= total (+ n 1)))))
      (when ok
        (buffer/push out 0)
        out))))

(defn dns-query [host qtype]
  (def name (dns-encode-name host))
  (when name
    (def out @"\x00\x00\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00")
    (buffer/push-string out name)
    (buffer/push out 0 qtype 0 1)
    out))

(defn dns-query-b64 [host qtype]
  (def pkt (dns-query host (if (= qtype "AAAA") 28 1)))
  (when pkt (b64url pkt)))

(defn doh-url [bootstrap host qtype]
  (string (doh-base bootstrap) "?dns=" (or (dns-query-b64 host qtype) "")))

(defn doh-resolve [bootstrap]
  (def pin (doh-pin bootstrap))
  (when pin (string pin ":443:" bootstrap)))

# --next keeps one process, so curl reuses the connection. --parallel
# would open more handshakes on the same radio. --fail-early is global:
# the first failed transfer ends the process, and --next does not clear
# it. It is set once (T-0192).
(defn doh-argv [bootstrap hosts]
  (def curl (or (os/getenv "JANUS_CURL") "curl"))
  (def pinned (doh-resolve bootstrap))
  (def argv @[curl "--fail-early"])
  (var i 0)
  (each host hosts
    (each qtype ["A" "AAAA"]
      (when (> i 0)
        (array/push argv "--next"))
      (set i (+ i 1))
      (array/push argv "--http2" "--silent" "--connect-timeout" "5")
      (when pinned
        (array/push argv "--resolve" pinned))
      (array/push argv "--max-time" "5")
      (array/push argv "-H" "accept: application/dns-message")
      (array/push argv "-w" doh-write)
      (array/push argv (doh-url bootstrap host qtype))))
  argv)

# command-out drops stderr. A certificate failure has to stay visible (T-0192).
(defn doh-command [argv]
  (def outf (file/temp))
  (def errf (file/temp))
  (def proc
    (try
      (os/spawn argv :p {:out outf :err errf})
      ([_] nil)))
  (if (nil? proc)
    (do
      (file/close outf)
      (file/close errf)
      @{:exit 127 :out "" :err "resolver did not start"})
    (do
      (def code (os/proc-wait proc))
      (os/proc-close proc)
      (file/seek outf :set 0)
      (file/seek errf :set 0)
      (def out (file/read outf :all))
      (def err (file/read errf :all))
      (file/close outf)
      (file/close errf)
      @{:exit (if (number? code) code 1)
        :out (if out (string out) "")
        :err (if err (string err) "")})))

(defn doh-exchange [argv]
  (def hook (dyn :doh-exchange))
  (if hook
    (hook argv)
    (doh-command argv)))

(defn dns-u16 [buf i]
  (when (and (>= i 0) (<= (+ i 2) (length buf)))
    (+ (blshift (get buf i) 8) (get buf (+ i 1)))))

# Follow a compression pointer, and leave the caller after the name as
# it sits in this record. A loop of pointers is not a name. The labels
# are collected so a question can be matched to the name that was asked.
(defn dns-read-name [buf i]
  (def n (length buf))
  (var pos i)
  (var end nil)
  (var jumps 0)
  (var done false)
  (var ok (and (>= i 0) (< i n)))
  (def labels @[])
  (var total 0)
  (while (and ok (not done) (< jumps 128))
    (if (>= pos n)
      (set ok false)
      (let [len (get buf pos)]
        (cond
          (= len 0)
          (do
            (when (= jumps 0) (set end (+ pos 1)))
            (set done true))
          (>= len 192)
          (if (>= (+ pos 1) n)
            (set ok false)
            (do
              (when (= jumps 0) (set end (+ pos 2)))
              (set pos (+ (blshift (band len 63) 8) (get buf (+ pos 1))))
              (++ jumps)))
          (>= len 64)
          (set ok false)
          (>= (+ pos 1 len) n)
          (set ok false)
          (do
            (array/push labels (string/slice buf (+ pos 1) (+ pos 1 len)))
            (+= total (+ len 1))
            (when (> total 255) (set ok false))
            (set pos (+ pos 1 len)))))))
  (when (and ok done (number? end))
    [(string/join labels ".") end]))

(defn dns-skip-name [buf i]
  (def got (dns-read-name buf i))
  (when got (in got 1)))

(defn dns-name-eq [a b]
  (and (string? a) (string? b)
       (= (string/ascii-lower a) (string/ascii-lower b))))

(defn dns-ipv4-text [buf i]
  (when (<= (+ i 4) (length buf))
    (string (get buf i) "." (get buf (+ i 1)) "." (get buf (+ i 2)) "." (get buf (+ i 3)))))

(defn dns-ipv6-text [buf i]
  (when (<= (+ i 16) (length buf))
    (def groups @[])
    (for k 0 8
      (def at (+ i (* k 2)))
      (array/push groups (+ (blshift (get buf at) 8) (get buf (+ at 1)))))
    (var best-at -1)
    (var best-len 0)
    (var run-at -1)
    (var run-len 0)
    (for k 0 8
      (if (= (in groups k) 0)
        (do
          (when (= run-len 0) (set run-at k))
          (++ run-len)
          (when (> run-len best-len)
            (set best-len run-len)
            (set best-at run-at)))
        (set run-len 0)))
    (if (< best-len 2)
      (string/join (map |(string/format "%x" $) groups) ":")
      (let [left (map |(string/format "%x" $) (array/slice groups 0 best-at))
            right (map |(string/format "%x" $) (array/slice groups (+ best-at best-len)))]
        (string (string/join left ":") "::" (string/join right ":"))))))

# A body that is not a DNS message is no address. Do not trim it and do
# not pass it to json-decode (T-0205). CLASS is IN. A truncated message
# is no address, so dig can ask again. When host or qtype is given, the
# question has to match that query.
(defn dns-message-address [text &opt host qtype]
  (def buf (string text))
  (def n (length buf))
  (when (>= n 12)
    (def flags (dns-u16 buf 2))
    (def qd (dns-u16 buf 4))
    (def an (dns-u16 buf 6))
    (def want (when qtype (if (= qtype "AAAA") 28 1)))
    (when (and (number? flags) (number? qd) (number? an)
               (>= qd 1)
               (not= (band flags 0x8000) 0)
               (= (band flags 0x0200) 0)
               (= (band flags 0x000f) 0))
      (var i 12)
      (var q 0)
      (var ok true)
      (while (and ok (< q qd))
        (def got (dns-read-name buf i))
        (def next (when got (in got 1)))
        (def qn (when got (in got 0)))
        (def typ (when next (dns-u16 buf next)))
        (def class (when next (dns-u16 buf (+ next 2))))
        (if (and next (number? typ) (number? class) (= class 1)
                 (or (nil? host) (dns-name-eq qn host))
                 (or (nil? want) (= typ want)))
          (set i (+ next 4))
          (set ok false))
        (++ q))
      (var v4 nil)
      (var v6 nil)
      (var a 0)
      (while (and ok (< a an) (< i n))
        (def next (dns-skip-name buf i))
        (def typ (when next (dns-u16 buf next)))
        (def class (when next (dns-u16 buf (+ next 2))))
        (def rdlen (when next (dns-u16 buf (+ next 8))))
        (if (and next (number? typ) (number? class) (number? rdlen)
                 (<= (+ next 10 rdlen) n))
          (do
            (def rdata (+ next 10))
            (cond
              (and (nil? v4) (= class 1) (= typ 1) (= rdlen 4))
              (set v4 (dns-ipv4-text buf rdata))
              (and (nil? v6) (= class 1) (= typ 28) (= rdlen 16))
              (set v6 (dns-ipv6-text buf rdata)))
            (set i (+ rdata rdlen)))
          (set ok false))
        (++ a))
      (when ok (or v4 v6)))))

(defn parse-doh [hosts text]
  (def parts (string/split doh-mark (string text)))
  (def answers @{})
  (var i 0)
  (each host hosts
    (each qtype ["A" "AAAA"]
      (def part (if (< i (length parts)) (in parts i) ""))
      (def ip (dns-message-address part host qtype))
      (when (and ip (nil? (get answers host)))
        (put answers host ip))
      (++ i)))
  answers)

(defn doh-note [res]
  (when (not= (or (get res :exit) 0) 0)
    (def err (string/trim (string (or (get res :err) ""))))
    (when (not= err "")
      (def flat (string/replace-all "\n" " " err))
      (def shown (if (> (length flat) 240) (string (string/slice flat 0 240) "...") flat))
      (eprint (string "janus: probe " shown)))))

(defn doh-lookup [hosts bootstrap]
  (if (or (empty? hosts) (nil? bootstrap) (= bootstrap ""))
    @{}
    (let [res (doh-exchange (doh-argv bootstrap hosts))]
      (doh-note res)
      (parse-doh hosts (or (get res :out) "")))))

(defn udp-one [dig host qtype bootstrap]
  (def argv @[dig "+short" "+time=2" "+tries=1"])
  (when (and bootstrap (not= bootstrap ""))
    (array/push argv (string "@" bootstrap)))
  (array/push argv host qtype)
  (def res (command-out argv))
  (when (= (get res :exit) 0) (first-ip (get res :out))))

(defn udp-lookup-dig [hosts bootstrap]
  (def dig (or (os/getenv "JANUS_DIG") "dig"))
  (def out @{})
  (each host hosts
    (def ip (or (udp-one dig host "A" bootstrap) (udp-one dig host "AAAA" bootstrap)))
    (when ip (put out host ip)))
  out)

(defn udp-lookup [hosts bootstrap]
  (def hook (dyn :udp-lookup))
  (if hook
    (hook hosts bootstrap)
    (udp-lookup-dig hosts bootstrap)))

(defn unique-hosts [hosts]
  (def out @[])
  (def seen @{})
  (each host hosts
    (when (and (string? host) (not= host "") (not (get seen host)))
      (put seen host true)
      (array/push out host)))
  out)

(defn resolve-probe-hosts [hosts bootstrap]
  (def out @{})
  (def names @[])
  (def plain @[])
  (each host (unique-hosts hosts)
    (cond
      (ip-literal? host) (put out host host)
      (dns-name? host) (array/push names host)
      (array/push plain host)))
  (when (> (length names) 0)
    # An address from DoH is kept. Every other name is dig, including an
    # empty body, a body that is not a DNS message, and an RCODE other
    # than 0. One answered name does not settle the rest (T-0192, T-0205).
    (def answers
      (if (and bootstrap (not= bootstrap ""))
        (doh-lookup names bootstrap)
        @{}))
    (eachk k answers
      (when (get answers k) (put out k (get answers k))))
    (def missed @[])
    (each host names
      (unless (get out host) (array/push missed host)))
    (when (> (length missed) 0)
      (def extra (udp-lookup missed bootstrap))
      (eachk k extra
        (when (get extra k) (put out k (get extra k))))))
  (when (> (length plain) 0)
    (def extra (udp-lookup plain bootstrap))
    (eachk k extra
      (when (get extra k) (put out k (get extra k)))))
  out)

(defn resolve-server [host bootstrap]
  (get (resolve-probe-hosts [host] bootstrap) host))

(defn exchange-node [engine node url timeout-ms port bootstrap dial]
  (def host (or (at node :server) ""))
  (if (nil? dial)
    @{:kind :harness :detail (string "resolver " (or bootstrap "system") " returned no address for " host)}
    (http-exchange engine (node-with-server node dial engine) url timeout-ms port bootstrap)))

(defn constrained-keys [value into]
  (cond
    (dictionary? value)
    (let [names (map string (keys value))]
      (cond
        (or (= (first names) "any") (= (first names) "all"))
        (each item (or (get value (first names)) @[]) (constrained-keys item into))
        (= (first names) "not")
        (constrained-keys (get value "not") into)
        (each name names
          (unless (find |(= name $) ["any" "all" "not"])
            (put into name true)))))
    (indexed? value)
    (each item value (constrained-keys item into))))

(defn model-constrained [model]
  (def into @{})
  (constrained-keys (get model "defaultTarget") into)
  (defn walk [rules]
    (each rule rules
      (constrained-keys (get rule "labels") into)
      (each entry (or (get rule "failover") @[])
        (when (dictionary? entry) (constrained-keys entry into)))))
  (walk (or (get model "rules") @[]))
  (each view (or (get model "lans") @[])
    (constrained-keys (get view "defaultTarget") into)
    (walk (or (get view "rules") @[])))
  into)

(defn node-name-set [nodes]
  (def names @{})
  (each node nodes (put names (tag-of node) true))
  names)

(defn keep-current [prev names]
  (def out @{})
  (when (dictionary? prev)
    (eachk k prev
      (def name (string k))
      (when (get names name)
        (put out name (get prev k)))))
  out)

(defn stamp-due? [prev now-s interval-ms]
  (or (not (number? prev))
      (>= (* (- now-s prev) 1000) interval-ms)))

(defn stored-number? [table name]
  (number? (get table name)))

(defn stored-entry? [table name]
  (not (nil? (get table name))))

# force or a due stamp probes every node. A node with no entry is still
# probed, and that run does not move the stamp (T-0081).
(defn full-probe? [force due]
  (or force due))

(defn probe-node? [full stored name present?]
  (or full (not (present? stored name))))

# 2xx stores true. Every other outcome, including no status, stores
# false and clears a mark that is already set (T-0081).
(defn record-http [row name status]
  (put row name (and (number? status) (>= status 200) (<= status 299)))
  row)

# Default in flight. One node at a time holds the engine lock for the
# whole list. Every node at once opens that many engines. The option
# janus.proxy.probe.workers replaces this, from 1 to 64 (D-0079, T-0082).
(def probe-workers 16)

(defn next-port [port]
  (+ probe-port-base (mod (+ (- port probe-port-base) 1) probe-port-span)))

# A port that already accepts a connection is a leftover listener.
# Skip it. The next probe does not bind that port (T-0101).
(defn assign-ports [nodes port pred]
  (var p port)
  (def jobs @[])
  (each node nodes
    (when (pred node)
      (var spins 0)
      (while (and (port-open? p) (< spins probe-port-span))
        (set p (next-port p))
        (++ spins))
      (array/push jobs [node p])
      (set p (next-port p))))
  [jobs p])

# The index moves here, and this function does not yield (T-0082).
(defn take-job [state]
  (def i (state :i))
  (if (>= i (length (state :jobs)))
    nil
    (do
      (put state :i (+ i 1))
      (in (state :jobs) i))))

(defn probe-worker-count [model]
  (def n (get model "probeWorkers"))
  (if (and (number? n) (>= n 1) (<= n 64))
    (math/floor n)
    probe-workers))

# os/execute would stall every fiber (T-0016). Spawn and proc-wait yield.
# cap is janus.proxy.probe.workers. Unset is 16 (D-0079, T-0082).
(defn run-workers [jobs f &opt cap]
  (default cap probe-workers)
  (def count (length jobs))
  (when (> count 0)
    (def width (min cap count))
    (def state @{:i 0 :jobs jobs :err nil})
    (def done (ev/chan))
    (for k 0 width
      (ev/go (fn []
               (defer (ev/give done true)
                 (try
                   (while (def job (take-job state))
                     (when (nil? (state :err))
                       (f job)))
                   ([e] (put state :err e)))))))
    (for k 0 width
      (ev/take done))
    (when (state :err)
      (error (state :err)))))

(defn note-exchange [name ex]
  (when (and ex (or (= (get ex :kind) :harness) (listen-failure? ex)))
    (probe-note name (or (get ex :detail) "probe harness failed")))
  (when (and ex (= (get ex :kind) :probe) (get ex :detail))
    (probe-note name (get ex :detail))))

(defn node-host [node]
  (def host (at node :server))
  (if (string? host) host ""))

# Names are filled before run-workers. A second pass reuses dials (T-0192).
(defn fill-dials [dials tried jobs bootstrap]
  (def need @[])
  (each job jobs
    (def host (node-host (in job 0)))
    (unless (get tried host)
      (put tried host true)
      (array/push need host)))
  (when (> (length need) 0)
    (def found (resolve-probe-hosts need bootstrap))
    (each host need
      (def ip (get found host))
      (when ip (put dials host ip)))))

(defn resolve-then [dials tried jobs bootstrap cap f]
  (fill-dials dials tried jobs bootstrap)
  (run-workers jobs (fn [job] (f job dials)) cap))

(defn probe-latency-job [engine timeout latency bootstrap dials job]
  (def node (in job 0))
  (def port (in job 1))
  (def name (tag-of node))
  (def host (node-host node))
  # TCP uses the address resolved before this tunnel (T-0083, T-0192).
  # A miss still stores the timeout (ADR-0030, T-0078).
  (def dial (get dials host))
  (if (nil? dial)
    (do
      (probe-note name (string "resolver " (or bootstrap "system") " returned no address for " host))
      (record-latency latency name nil nil timeout))
    (let [tcp (tcp-sample dial (or (at node :port) 0) timeout)]
      (if (nil? tcp)
        (do
          (probe-note name (string "tcp " dial " " (or (at node :port) 0) " did not connect"))
          (record-latency latency name nil nil timeout))
        (let [ex (http-exchange engine (node-with-server node dial engine) latency-url timeout port bootstrap)]
          (note-exchange name ex)
          (apply-sample latency name ex timeout))))))

# A bind failure leaves a stored mark. Any other missing status clears it
# (T-0081, T-0101).
(defn finish-http [row name ex]
  (unless (listen-failure? ex)
    (def status (when (and ex (not= (get ex :kind) :harness)) (get ex :status)))
    (record-http row name status))
  row)

(defn probe-http-job [engine url timeout row bootstrap dials job]
  (def node (in job 0))
  (def ex (exchange-node engine node url timeout (in job 1) bootstrap (get dials (node-host node))))
  (note-exchange (tag-of node) ex)
  (finish-http row (tag-of node) ex))

(defn sibling-path [path name]
  (var slash -1)
  (var i 0)
  (each c path
    (when (= c (chr "/")) (set slash i))
    (++ i))
  (string (string/slice path 0 (+ slash 1)) name))

(defn parent-dir [path]
  (var slash -1)
  (var i 0)
  (each c path
    (when (= c (chr "/")) (set slash i))
    (++ i))
  (cond
    (< slash 0) "."
    (= slash 0) "/"
    (string/slice path 0 slash)))

# write-temp, fsync, rename (*05* §5). A rename without fsync can come
# back as a short file after power loss (T-0068).
# (each) yields bytes. Comparing a byte to "/" never matches (T-0069).
# JANUS_SYNC is the absolute sync. A label render check empties PATH.
(defn fsync-path [path]
  (def bin (or (os/getenv "JANUS_SYNC") "sync"))
  (def code (os/execute [bin "--" path] :p))
  (unless (= code 0)
    (error (string "janus: sync " path))))

(defn spit-atomic [path text]
  (def tmp (string path ".tmp"))
  (try
    (do
      (spit tmp text)
      (os/chmod tmp 8r600)
      (fsync-path tmp)
      (os/rename tmp path)
      (fsync-path (parent-dir path)))
    ([err]
      (try (os/rm tmp) ([_] nil))
      (error err))))

(defn run-probes [model nodes engine latency-path probes-path &opt force]
  (def defs (label-defs model))
  (def want (model-constrained model))
  (def names (node-name-set nodes))
  (def stamp-path (sibling-path latency-path "probe-stamp.json"))
  (def stamps (or (read-json-file stamp-path) @{}))
  (def http-stamps (if (dictionary? (get stamps "http")) (get stamps "http") @{}))
  (def now (os/time))
  (def prev-lat (or (read-json-file latency-path) @{}))
  (def latency (keep-current prev-lat names))
  (def bootstrap (probe-bootstrap model))
  (def dials @{})
  (def tried @{})
  (def cap (probe-worker-count model))
  (var port (random-port))
  (when (get want "latency")
    (def full (full-probe? force (stamp-due? (get stamps "latency") now (duration-ms (get (get defs "latency") "interval") 1500000))))
    (def timeout (duration-ms (get (get defs "latency") "timeout") 3000))
    (ensure-probe-dir)
    (def assigned (assign-ports nodes port (fn [node] (probe-node? full latency (tag-of node) stored-number?))))
    (set port (in assigned 1))
    (resolve-then dials tried (in assigned 0) bootstrap cap (fn [job dials] (probe-latency-job engine timeout latency bootstrap dials job)))
    # The timer measures from the end of the run (T-0080). A gap fill
    # does not move this stamp (T-0081).
    (when full (put stamps "latency" now)))
  (def prev-http (or (read-json-file probes-path) @{}))
  (def probes @{})
  (eachk key defs
    (def name (string key))
    (def spec (get defs key))
    (def rules (or (get spec "rules") @[]))
    (when (and (get want name) (= (length rules) 1) (= (get (get (get rules 0) "match") "kind") "http"))
      (def match (get (get rules 0) "match"))
      (def row (keep-current (get prev-http name) names))
      (def interval (duration-ms (get match "interval") 3600000))
      (def full (full-probe? force (stamp-due? (get http-stamps name) now interval)))
      (def url (get match "url"))
      (def timeout (duration-ms (get match "timeout") 5000))
      (ensure-probe-dir)
      (def assigned (assign-ports nodes port (fn [node] (probe-node? full row (tag-of node) stored-entry?))))
      (set port (in assigned 1))
      (resolve-then dials tried (in assigned 0) bootstrap cap (fn [job dials] (probe-http-job engine url timeout row bootstrap dials job)))
      (when full (put http-stamps name now))
      (put probes name row)))
  (put stamps "http" http-stamps)
  (spit-atomic latency-path (json-encode latency))
  (spit-atomic probes-path (json-encode probes))
  (spit-atomic stamp-path (json-encode stamps)))

(defn label-expect [ok msg]
  (unless ok (die (string "janus: label-check " msg))))

# This stays its own function. label-self-check has more than 255 slots,
# and Janet's upvalue index is one byte, so a closure there reads the
# wrong local (T-0102).
(defn count-workers [jobs cap]
  (var inflight 0)
  (var peak 0)
  (def seen @{})
  (run-workers jobs
    (fn [job]
      (++ inflight)
      (when (> inflight peak) (set peak inflight))
      (command-out ["sleep" "0.05"])
      (-- inflight)
      (put seen (in job 0) true))
    cap)
  @{:peak peak :seen seen})

(defn check-probe-workers []
  (def wide (count-workers (seq [i :range [0 20]] [i]) probe-workers))
  (label-expect (= (length (wide :seen)) 20) "workers cover every job")
  (label-expect (<= (wide :peak) probe-workers) "workers stay at the cap")
  (label-expect (> (wide :peak) 1) "workers overlap")
  (def narrow (count-workers (seq [i :range [0 6]] [i]) 2))
  (label-expect (= (length (narrow :seen)) 6) "a lower cap still covers every job")
  (label-expect (<= (narrow :peak) 2) "the option lowers the cap")
  (label-expect (> (narrow :peak) 1) "a cap of two still overlaps"))

(defn unhex [s]
  (def b (buffer/new (div (length s) 2)))
  (var i 0)
  (while (< i (length s))
    (buffer/push b (scan-number (string "0x" (string/slice s i (+ i 2)))))
    (set i (+ i 2)))
  b)

# Packed replies for the self-check. The live exchange is the same wire
# format (T-0205).
(defn dns-pack-reply [host qtype rcode answer]
  (def qname (dns-encode-name host))
  (def qcode (if (= qtype "AAAA") 28 1))
  (when qname
    (def out @"")
    (buffer/push out 0 0 0x81 (bor 0x80 (band rcode 15)) 0 1 0 (if answer 1 0) 0 0 0 0)
    (buffer/push-string out qname)
    (buffer/push out 0 qcode 0 1)
    (when answer
      (buffer/push out 0xc0 0x0c 0 qcode 0 1 0 0 0 60)
      (if (= qcode 1)
        (do
          (buffer/push out 0 4)
          (each part (string/split "." answer)
            (buffer/push out (scan-number part))))
        (let [raw (ipv6-bytes answer)]
          (buffer/push out 0 16)
          (when raw (buffer/push-string out raw)))))
    (string out)))

# Live AliDNS answers a name with CNAME, then A, plus OPT. The parser
# has to walk that shape. CNAME alone is no address.
(defn dns-pack-cname [host alias address]
  (def qname (dns-encode-name host))
  (def cname (dns-encode-name alias))
  (when (and qname cname)
    (def out @"")
    (def answers (if address 2 1))
    (def extra (if address 1 0))
    (buffer/push out 0 0 0x81 0x80 0 1 0 answers 0 0 0 extra)
    (buffer/push-string out qname)
    (buffer/push out 0 1 0 1)
    (buffer/push out 0xc0 0x0c 0 5 0 1 0 0 0 60)
    (buffer/push out (brshift (length cname) 8) (band (length cname) 255))
    (buffer/push-string out cname)
    (when address
      (buffer/push-string out cname)
      (buffer/push out 0 1 0 1 0 0 0 60 0 4)
      (each part (string/split "." address)
        (buffer/push out (scan-number part)))
      (buffer/push out 0 0 41 0x04 0xd0 0 0 0 0 0 0))
    (string out)))

# Live AliDNS compresses the CNAME rdata to a pointer into the question.
# The parser skips that rdata by length and still reads the following A.
(defn dns-pack-cname-ptr [host alias address]
  (def qname (dns-encode-name host))
  (def cname (dns-encode-name alias))
  (when (and qname cname
             (> (length qname) (length cname))
             (= (string/slice qname (- (length qname) (length cname))) (string cname)))
    (def out @"")
    (def answers (if address 2 1))
    (def extra (if address 1 0))
    (def ptr (+ 12 (- (length qname) (length cname))))
    (buffer/push out 0 0 0x81 0x80 0 1 0 answers 0 0 0 extra)
    (buffer/push-string out qname)
    (buffer/push out 0 1 0 1)
    (buffer/push out 0xc0 0x0c 0 5 0 1 0 0 0 60)
    (buffer/push out 0 2 0xc0 ptr)
    (when address
      (buffer/push out 0xc0 ptr)
      (buffer/push out 0 1 0 1 0 0 0 60 0 4)
      (each part (string/split "." address)
        (buffer/push out (scan-number part)))
      (buffer/push out 0 0 41 0x04 0xd0 0 0 0 0 0 0))
    (string out)))

(defn dns-pack-class [host qtype answer class]
  (def packed (dns-pack-reply host qtype 0 answer))
  (when packed
    (def out @"")
    (buffer/push-string out packed)
    (def qname (dns-encode-name host))
    (def class-at (+ 12 (length qname) 4 2 2))
    (put out class-at (brshift class 8))
    (put out (+ class-at 1) (band class 255))
    (string out)))

(defn dns-pack-tc [host qtype answer]
  (def packed (dns-pack-reply host qtype 0 answer))
  (when packed
    (def out @"")
    (buffer/push-string out packed)
    (put out 2 (bor (get out 2) 0x02))
    (string out)))

(defn dns-pack-pointer-loop []
  (def out @"")
  (buffer/push out 0 0 0x81 0x80 0 1 0 0 0 0 0 0)
  (buffer/push out 0xc0 0x0c 0 1 0 1)
  (string out))

(defn check-probe-resolve []
  (label-expect (= (probe-worker-count @{}) 16) "unset workers stay 16")
  (label-expect (= (probe-worker-count @{"probeWorkers" 4}) 4) "the option sets the cap")
  (label-expect (= (probe-worker-count @{"probeWorkers" 0}) 16) "zero stays the default")
  (label-expect (= (probe-worker-count @{"probeWorkers" 65}) 16) "a cap above 64 stays the default")
  (label-expect (= (doh-url "223.5.5.5" "a.example" "A")
                   (string "https://dns.alidns.com/dns-query?dns=" (dns-query-b64 "a.example" "A")))
                "doh uses the certificate name")
  (label-expect (= (doh-url "223.6.6.6" "a.example" "A")
                   (string "https://dns.alidns.com/dns-query?dns=" (dns-query-b64 "a.example" "A")))
                "the second china address uses the same name")
  (label-expect (= (doh-url "77.88.8.8" "a.example" "A")
                   (string "https://common.dot.dns.yandex.net/dns-query?dns=" (dns-query-b64 "a.example" "A")))
                "doh uses the russia certificate name")
  (label-expect (= (doh-url "77.88.8.1" "a.example" "AAAA")
                   (string "https://common.dot.dns.yandex.net/dns-query?dns=" (dns-query-b64 "a.example" "AAAA")))
                "the second russia address uses the same name")
  (label-expect (= (doh-url "198.51.100.1" "a.example" "A")
                   (string "https://198.51.100.1/dns-query?dns=" (dns-query-b64 "a.example" "A")))
                "an unknown bootstrap uses its address")
  (label-expect (= (doh-url "2001:db8::53" "a.example" "AAAA")
                   (string "https://[2001:db8::53]/dns-query?dns=" (dns-query-b64 "a.example" "AAAA")))
                "an ipv6 bootstrap is bracketed")
  (label-expect (nil? (string/find "name=" (doh-url "223.5.5.5" "a.example" "A"))) "doh does not use the json name query")
  (label-expect (= (string (dns-query "a.example" 1))
                   (string (unhex "0000010000010000000000000161076578616d706c650000010001")))
                "a.example A is the RFC 8484 query bytes")
  (label-expect (= (dns-query-b64 "a.example" "A") "AAABAAABAAAAAAAAAWEHZXhhbXBsZQAAAQAB")
                "a.example A is the RFC 8484 dns= value")
  (label-expect (= (dns-query-b64 "example.com" "A") "AAABAAABAAAAAAAAB2V4YW1wbGUDY29tAAABAAE")
                "example.com A is the RFC 8484 dns= value")
  (label-expect (= (dns-query-b64 "www.github.com" "A") "AAABAAABAAAAAAAAA3d3dwZnaXRodWIDY29tAAABAAE")
                "www.github.com A is the RFC 8484 dns= value")
  (label-expect (= (dns-query-b64 "a.example" "AAAA") "AAABAAABAAAAAAAAAWEHZXhhbXBsZQAAHAAB")
                "a.example AAAA is the RFC 8484 dns= value")
  (label-expect (= (dns-query-b64 "a.example." "A") "AAABAAABAAAAAAAAAWEHZXhhbXBsZQAAAQAB")
                "a trailing FQDN dot encodes as a.example")
  (label-expect (nil? (dns-query-b64 "a..example" "A"))
                "an empty label is not an RFC 8484 query")
  (label-expect (dns-name? "a.example.") "a trailing FQDN dot is a DNS name")
  (label-expect (not (dns-name? "a..example")) "an empty label is not a DNS name")
  (label-expect (= (dns-message-address (dns-pack-reply "a.example" "A" 0 "203.0.113.10") "a.example" "A")
                   "203.0.113.10")
                "a wire A answer is an address")
  (label-expect (= (dns-message-address (dns-pack-cname "www.github.com" "github.com" "20.247.166.64")
                                       "www.github.com" "A")
                   "20.247.166.64")
                "a CNAME then A plus OPT is an address")
  (label-expect (nil? (dns-message-address (dns-pack-cname "www.github.com" "github.com" nil)
                                          "www.github.com" "A"))
                "a CNAME with no A is no address")
  (label-expect (= (dns-message-address (dns-pack-cname-ptr "www.github.com" "github.com" "20.247.166.64")
                                       "www.github.com" "A")
                   "20.247.166.64")
                "a compressed CNAME then A plus OPT is an address")
  (label-expect (nil? (dns-message-address (dns-pack-cname-ptr "www.github.com" "github.com" nil)
                                          "www.github.com" "A"))
                "a compressed CNAME with no A is no address")
  (label-expect (nil? (dns-message-address (dns-pack-pointer-loop) "a.example" "A"))
                "a pointer loop is no address")
  (label-expect (nil? (dns-message-address (dns-pack-class "a.example" "A" "203.0.113.10" 3)
                                          "a.example" "A"))
                "CLASS CH is no address")
  (label-expect (nil? (dns-message-address (dns-pack-tc "a.example" "A" "203.0.113.10")
                                          "a.example" "A"))
                "a truncated message is no address")
  (label-expect (nil? (dns-message-address (dns-pack-reply "b.example" "A" 0 "203.0.113.10")
                                          "a.example" "A"))
                "a question for another name is no address")
  (label-expect (nil? (dns-message-address (string " " (dns-pack-reply "a.example" "A" 0 "203.0.113.10"))
                                          "a.example" "A"))
                "a leading space before a DNS message is no address")
  (label-expect (nil? (dns-message-address "no 'dns' query parameter found"))
                "an alidns 400 body is no address")
  (label-expect (nil? (dns-message-address "Not Found"))
                "a yandex 404 body is no address")
  (label-expect (nil? (dns-message-address (dns-pack-reply "a.example" "A" 3 nil)))
                "nxdomain is no address")
  (var calls 0)
  (def literal
    (with-dyns [:doh-exchange (fn [_] (++ calls) @{:exit 0 :out ""})]
      (resolve-server "203.0.113.10" "223.5.5.5")))
  (label-expect (= literal "203.0.113.10") "an address skips the resolver")
  (label-expect (= calls 0) "an address does not open DoH")
  (def mark doh-mark)
  (def body
    (string
      (dns-pack-reply "a.example" "A" 0 "203.0.113.10") mark
      (dns-pack-reply "a.example" "AAAA" 0 nil) mark
      (dns-pack-reply "b.example" "A" 3 nil) mark
      (dns-pack-reply "b.example" "AAAA" 0 "2001:db8::10") mark))
  (var argv nil)
  (var udp-n 0)
  (def log @[])
  (def jobs @[
    [@{:server "a.example" :name "a"} 20000]
    [@{:server "b.example" :name "b"} 20001]
    [@{:server "203.0.113.9" :name "ip"} 20002]])
  (def dials @{})
  (def tried @{})
  (with-dyns [:doh-exchange (fn [args]
                              (set argv args)
                              (array/push log :doh)
                              @{:exit 0 :out body})
              :udp-lookup (fn [_hosts _bootstrap]
                            (++ udp-n)
                            @{})]
    (resolve-then dials tried jobs "223.5.5.5" 2
      (fn [job got]
        (array/push log :tunnel)
        (when (= (node-host (in job 0)) "a.example")
          (label-expect (= (get got "a.example") "203.0.113.10") "the tunnel dials the DoH address"))))
    (resolve-then dials tried jobs "223.5.5.5" 2
      (fn [_job _got] (array/push log :again))))
  (label-expect (= udp-n 0) "a DoH answer does not also query dig")
  (label-expect (= (get log 0) :doh) "names resolve before the tunnels")
  (label-expect (= (length (filter |(= $ :tunnel) log)) 3) "each job opens after the lookup")
  (label-expect (= (length (filter |(= $ :doh) log)) 1) "one DoH exchange covers the pass")
  (label-expect (= (length (filter |(= $ :again) log)) 3) "a second pass reuses the lookup")
  (label-expect (= (get dials "b.example") "2001:db8::10") "aaaa fills a name with no A")
  (label-expect (= (get dials "203.0.113.9") "203.0.113.9") "a literal is not queried")
  (label-expect (nil? (find |(= $ "--parallel") argv)) "doh does not open one handshake per name")
  (label-expect (nil? (find |(= $ "--insecure") argv)) "doh checks the certificate")
  (label-expect (nil? (find |(= $ "-k") argv)) "doh does not skip certificate checks")
  (label-expect (not (nil? (find |(= $ "--http2") argv))) "doh asks for http2")
  (label-expect (= (length (filter |(= $ "--next") argv)) 3) "one process carries every query")
  (label-expect (= (length (filter |(= $ "--fail-early") argv)) 1) "a failed transfer stops the process")
  (label-expect (= (length (filter |(= $ "--resolve") argv)) 4) "every query keeps the pinned address")
  (label-expect (not (nil? (find |(= $ "dns.alidns.com:443:223.5.5.5") argv))) "doh connects to the bootstrap address")
  (label-expect (not (nil? (find |(= $ (doh-url "223.5.5.5" "a.example" "A")) argv))) "the first query is A")
  (label-expect (not (nil? (find |(= $ (doh-url "223.5.5.5" "b.example" "AAAA")) argv))) "the last query is AAAA")
  (label-expect (not (nil? (find |(= $ "accept: application/dns-message") argv))) "doh asks for a dns message")
  (label-expect (nil? (find |(= $ "accept: application/dns-json") argv)) "doh does not ask for json")
  (label-expect (nil? (find |(number? (string/find "https://223.5.5.5/" (string $))) argv)) "the certificate name is not the bare address")
  (label-expect (nil? (find |(number? (string/find "203.0.113.9" (string $))) argv)) "the literal is not a query")
  (var url-at nil)
  (var next-at nil)
  (var fail-at nil)
  (var argi 0)
  (each item argv
    (when (and (nil? url-at) (number? (string/find "/dns-query?" item))) (set url-at argi))
    (when (and (nil? next-at) (= item "--next")) (set next-at argi))
    (when (and (nil? fail-at) (= item "--fail-early")) (set fail-at argi))
    (++ argi))
  (label-expect (and url-at next-at (< url-at next-at)) "the first query is before --next")
  (label-expect (and fail-at url-at (< fail-at url-at)) "a failed transfer is armed before the first query")
  (def bare (doh-argv "198.51.100.1" ["a.example"]))
  (label-expect (not (nil? (find |(= $ "--fail-early") bare))) "an unknown bootstrap still stops on the first failure")
  (label-expect (nil? (find |(= $ "--resolve") bare)) "an unknown bootstrap has no pinned name")
  (label-expect (not (nil? (find |(= $ (doh-url "198.51.100.1" "a.example" "A")) bare))) "an unknown bootstrap queries its address")
  (var udp-hosts nil)
  (def missed
    (with-dyns [:doh-exchange (fn [_] @{:exit 60 :out ""})
                :udp-lookup (fn [hosts _bootstrap]
                              (set udp-hosts hosts)
                              @{"a.example" "203.0.113.8"})]
      (resolve-probe-hosts ["a.example" "203.0.113.9"] "223.5.5.5")))
  (label-expect (= (get missed "a.example") "203.0.113.8") "a failed DoH exchange uses dig before the tunnels")
  (label-expect (= (get missed "203.0.113.9") "203.0.113.9") "a failed DoH exchange still keeps a literal")
  (label-expect (and udp-hosts (= (length udp-hosts) 1) (= (in udp-hosts 0) "a.example")) "dig is only the names DoH did not answer")
  (var saw :missing)
  (def via
    (with-dyns [:doh-exchange (fn [_] (set saw :doh) @{:exit 0 :out ""})
                :udp-lookup (fn [_hosts bootstrap]
                              (set saw bootstrap)
                              @{"a.example" "203.0.113.7"})]
      (resolve-probe-hosts ["a.example"] nil)))
  (label-expect (= saw nil) "no bootstrap does not invent a DoH server")
  (label-expect (= (get via "a.example") "203.0.113.7") "no bootstrap still resolves before the tunnels")
  (def mark2 doh-mark)
  (def cut
    (string
      (dns-pack-reply "a.example" "A" 0 "203.0.113.10") mark2
      (dns-pack-reply "a.example" "AAAA" 0 nil) mark2))
  (var cut-udp nil)
  (def cut-out
    (with-dyns [:doh-exchange (fn [_] @{:exit 28 :out cut :err "curl: (28) Operation timed out"})
                :udp-lookup (fn [hosts _bootstrap]
                              (set cut-udp hosts)
                              @{"b.example" "203.0.113.11"})]
      (resolve-probe-hosts ["a.example" "b.example"] "223.5.5.5")))
  (label-expect (= (get cut-out "a.example") "203.0.113.10") "a partial exchange keeps the address it got")
  (label-expect (= (get cut-out "b.example") "203.0.113.11") "a name with no body is digged")
  (label-expect (and cut-udp (= (length cut-udp) 1) (= (in cut-udp 0) "b.example")) "dig skips a name that already has an address")
  (def denied
    (string
      (dns-pack-reply "a.example" "A" 0 "203.0.113.10") mark2
      (dns-pack-reply "a.example" "AAAA" 0 nil) mark2
      (dns-pack-reply "b.example" "A" 3 nil) mark2
      (dns-pack-reply "b.example" "AAAA" 2 nil) mark2))
  (var denied-udp nil)
  (def denied-out
    (with-dyns [:doh-exchange (fn [_] @{:exit 0 :out denied})
                :udp-lookup (fn [hosts _bootstrap]
                              (set denied-udp hosts)
                              @{"b.example" "203.0.113.12"})]
      (resolve-probe-hosts ["a.example" "b.example"] "223.5.5.5")))
  (label-expect (= (get denied-out "a.example") "203.0.113.10") "RCODE 0 with an address is kept")
  (label-expect (= (get denied-out "b.example") "203.0.113.12") "an RCODE other than 0 is digged")
  (label-expect (and denied-udp (= (length denied-udp) 1) (= (in denied-udp 0) "b.example")) "dig is that name only")
  (var text-udp nil)
  (def text-out
    (with-dyns [:doh-exchange (fn [_] @{:exit 0 :out "no 'dns' query parameter found"})
                :udp-lookup (fn [hosts _bootstrap]
                              (set text-udp hosts)
                              @{"a.example" "203.0.113.13"})]
      (resolve-probe-hosts ["a.example"] "223.5.5.5")))
  (label-expect (= (get text-out "a.example") "203.0.113.13") "a body that is not a DNS message is digged")
  (label-expect (and text-udp (= (length text-udp) 1) (= (in text-udp 0) "a.example")) "dig runs after a body that is not a DNS message"))

(defn pb-varint [n]
  (def b @"")
  (var x n)
  (while true
    (def byte (band x 127))
    (set x (brshift x 7))
    (if (> x 0)
      (buffer/push b (bor byte 128))
      (do (buffer/push b byte) (break))))
  b)

(defn pb-cat [& parts]
  (def b @"")
  (each p parts (buffer/push-string b (string p)))
  b)

(defn pb-ld [field payload]
  (pb-cat (pb-varint (bor (blshift field 3) 2)) (pb-varint (length payload)) payload))

(defn pb-var [field n]
  (pb-cat (pb-varint (blshift field 3)) (pb-varint n)))

(defn label-self-check []
  (def argv (tcp-argv "127.0.0.1;id" 443 1000))
  (label-expect (= (get argv 4) "echo >/dev/tcp/\"$1\"/\"$2\"") "tcp script stays a template")
  (label-expect (= (get argv 6) "127.0.0.1;id") "tcp host is one argument")
  (def ready (port-open-argv 9))
  (label-expect (= (get ready 4) "exec 3<>/dev/tcp/127.0.0.1/\"$1\"") "readiness script writes nothing")
  (label-expect (nil? (string/find "echo" (get ready 4))) "readiness script has no echo")
  (label-expect (= (get ready 6) "9") "readiness port is one argument")
  (label-expect (nil? (tcp-argv "h" 0 1000)) "port 0 is rejected")
  (label-expect (nil? (tcp-argv "h" 70000 1000)) "port above 65535 is rejected")
  (label-expect (= (get (get (label-defs @{}) "latency") "interval") "25m") "unset latency interval is 25m")
  (label-expect (= (latency-result 204 180 3000) 180) "204 stores the sample")
  (label-expect (= (latency-result 200 12 3000) 12) "200 stores the sample")
  (label-expect (= (latency-result 299 1 3000) 1) "299 stores the sample")
  (label-expect (= (latency-result 503 10 3000) 3000) "503 stores the timeout")
  (label-expect (= (latency-result 302 10 3000) 3000) "a redirect stores the timeout")
  (label-expect (= (latency-result 0 10 3000) 3000) "status 0 stores the timeout")
  (label-expect (= (latency-result nil 10 3000) 3000) "a missing status stores the timeout")
  (label-expect (= (latency-result 204 nil 3000) 3000) "a missing time stores the timeout")
  (def row @{"n" 292})
  (record-latency row "n" nil nil 3000)
  (label-expect (= (get row "n") 3000) "a failed probe replaces the sample")
  (record-latency row "n" 204 180 3000)
  (label-expect (= (get row "n") 180) "a 204 replaces the timeout")
  (def kept @{"n" 292})
  (apply-sample kept "n" @{:kind :harness :detail "engine did not start"} 3000)
  (label-expect (= (get kept "n") 3000) "a harness failure stores the timeout")
  (put kept "n" 292)
  (def bound (readiness-failure "listen tcp 127.0.0.1:38216: bind: address already in use"))
  (label-expect (listen-failure? bound) "a bind failure is a listen failure")
  (apply-sample kept "n" bound 3000)
  (label-expect (= (get kept "n") 292) "a bind failure keeps the sample")
  (def rejected (readiness-failure "unknown transport type: h2"))
  (label-expect (= (get rejected :kind) :harness) "a rejected config is a harness failure")
  (apply-sample kept "n" rejected 3000)
  (label-expect (= (get kept "n") 3000) "a rejected config stores the timeout")
  (def quiet (readiness-failure ""))
  (label-expect (= (get quiet :kind) :harness) "a silent exit is a harness failure")
  (label-expect (= (get quiet :detail) "probe engine did not listen") "a silent exit names the miss")
  (def one-listen "   4: 0100007F:4E20 00000000:0000 0A 00000000:00000000 00:00000000 00000000 0 0 1 1\n")
  (label-expect (nil? (shared-listen one-listen 20000)) "one listener is the probe")
  (def two-listen (string one-listen one-listen))
  (def shared (shared-listen two-listen 20000))
  (label-expect (listen-failure? shared) "two listeners are a bind failure")
  (put kept "n" 292)
  (apply-sample kept "n" shared 3000)
  (label-expect (= (get kept "n") 292) "a shared listen keeps the sample")
  (def two-buf (buffer two-listen))
  (label-expect (buffer? two-buf) "the live table is a buffer")
  (label-expect (not (string? two-buf)) "a slurp buffer is not a string")
  (def shared-buf (shared-listen two-buf 20000))
  (label-expect (listen-failure? shared-buf) "a slurp buffer still counts two listeners")
  (put kept "n" 292)
  (apply-sample kept "n" shared-buf 3000)
  (label-expect (= (get kept "n") 292) "a shared listen in a buffer keeps the sample")
  (label-expect (nil? (shared-listen (buffer one-listen) 20000)) "one listener buffer is the probe")
  (def established "   0: 0100007F:4E20 0100007F:0050 01 00000000:00000000 00:00000000 00000000 0 0 1 1\n")
  (label-expect (= (count-loopback-listeners established 20000) 0) "an established socket is not a listener")
  (def wildcard "   0: 00000000:4E20 00000000:0000 0A 00000000:00000000 00:00000000 00000000 0 0 1 1\n")
  (label-expect (= (count-loopback-listeners wildcard 20000) 0) "a wildcard listen is not the probe port")
  (apply-sample kept "n" @{:kind :probe :status 0 :ms 10} 3000)
  (label-expect (= (get kept "n") 3000) "a connect failure stores the timeout")
  (apply-sample kept "n" @{:kind :ok :status 204 :ms 180} 3000)
  (label-expect (= (get kept "n") 180) "a finished 204 stores the sample")
  (label-expect (= (resolve-server "203.0.113.10" "223.5.5.5") "203.0.113.10") "an address skips the resolver")
  (def demo @{:name "n" :protocol "trojan" :server "node.example" :port 443
              :tls @{:enable true :serverName "node.example"}
              :trojan @{:password "secret"}})
  (def dialed (node-with-server demo "203.0.113.10"))
  (def cfg (probe-config "sing-box" dialed 20000 "u" "p" "223.5.5.5"))
  (label-expect (= (get-in cfg [:route :default_domain_resolver]) "probe-dns") "probe uses the bootstrap resolver")
  (label-expect (= (get-in cfg [:dns :servers 0 :server]) "223.5.5.5") "probe dns is the bootstrap address")
  (label-expect (= (get-in cfg [:dns :servers 0 :detour]) "direct") "probe dns leaves on the direct outbound")
  (label-expect (= (get-in cfg [:outbounds 1 :routing_mark]) 74) "probe direct uses the engine mark")
  (label-expect (= (get-in cfg [:outbounds 0 :server]) "203.0.113.10") "probe dials the resolved address")
  (label-expect (= (get-in cfg [:outbounds 0 :tls :server_name]) "node.example") "tls name stays the node name")
  (def xcfg (probe-config "xray" dialed 20000 "u" "p" "223.5.5.5"))
  (label-expect (= (get-in xcfg [:outbounds 0 :settings :servers 0 :address]) "203.0.113.10") "xray dials the resolved address")
  (label-expect (= (get-in xcfg [:outbounds 0 :streamSettings :tlsSettings :serverName]) "node.example") "xray keeps the tls name")
  (label-expect (= (get-in xcfg [:outbounds 0 :streamSettings :sockopt :mark]) 74) "xray uses the engine mark")
  (label-expect (= (get-in xcfg [:inbounds 0 :protocol]) "socks") "xray probe listens on socks")
  (def bare @{:name "bare" :protocol "vmess" :server "vmess.example" :port 443
              :tls @{:enable true :serverName nil}
              :vmess @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811" :security "auto" :alterId 0}})
  (def bare-dial (node-with-server bare "203.0.113.20"))
  (label-expect (= (at bare-dial :server) "203.0.113.20") "a bare node dials the address")
  (label-expect (= (at-in bare-dial [:tls :serverName]) "vmess.example") "a missing tls name keeps the hostname")
  (label-expect (nil? (at-in bare [:tls :serverName])) "the node tls name stays unset")
  (def bare-box (probe-config "sing-box" bare-dial 20001 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in bare-box [:outbounds 0 :tls :server_name]) "vmess.example") "sing-box keeps a filled tls name")
  (def bare-xray (probe-config "xray" bare-dial 20001 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in bare-xray [:outbounds 0 :settings :vnext 0 :address]) "203.0.113.20") "xray vmess dials the address")
  (label-expect (= (get-in bare-xray [:outbounds 0 :streamSettings :tlsSettings :serverName]) "vmess.example") "xray vmess keeps the hostname")
  (def ws @{:name "ws" :protocol "vless" :server "ws.example" :port 443
            :tls @{:enable true :serverName nil}
            :transport @{:type "ws" :path "/ray" :host nil}
            :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def ws-dial (node-with-server ws "203.0.113.30"))
  (label-expect (= (at-in ws-dial [:transport :host]) "ws.example") "an empty transport host keeps the hostname")
  (label-expect (nil? (at-in ws [:transport :host])) "the node transport host stays unset")
  (def ws-xray (probe-config "xray" ws-dial 20002 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in ws-xray [:outbounds 0 :streamSettings :wsSettings :host]) "ws.example") "xray websocket host is its own field")
  (label-expect (nil? (get-in ws-xray [:outbounds 0 :streamSettings :wsSettings :headers])) "xray websocket has no host header")
  (def ws-box (probe-config "sing-box" ws-dial 20002 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in ws-box [:outbounds 0 :transport :headers :Host]) "ws.example") "sing-box websocket host is a header")
  (label-expect (nil? (get-in ws-box [:outbounds 0 :transport :host])) "sing-box websocket has no host field")
  (def grpc @{:name "g" :protocol "vless" :server "grpc.example" :port 443
              :tls @{:enable true :serverName "grpc.example"}
              :transport @{:type "grpc" :serviceName "GunService" :host nil}
              :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def grpc-dial (node-with-server grpc "203.0.113.40"))
  (def grpc-box (probe-config "sing-box" grpc-dial 20003 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in grpc-box [:outbounds 0 :transport :service_name]) "GunService") "sing-box grpc keeps the service name")
  (label-expect (nil? (get-in grpc-box [:outbounds 0 :transport :host])) "sing-box grpc has no host field")
  (def grpc-xray (probe-config "xray" grpc-dial 20003 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in grpc-xray [:outbounds 0 :streamSettings :grpcSettings :serviceName]) "GunService") "xray grpc keeps the service name")
  (label-expect (nil? (get-in grpc-xray [:outbounds 0 :streamSettings :grpcSettings :authority])) "xray grpc leaves authority empty when the tls name is set")
  (label-expect (nil? (get-in grpc-xray [:outbounds 0 :streamSettings :grpcSettings :headers])) "xray grpc has no host header")
  (def grpc-sni @{:name "gsni" :protocol "vless" :server "grpc.example" :port 443
                  :tls @{:enable true :serverName "sni.example"}
                  :transport @{:type "grpc" :serviceName "GunService" :host nil}
                  :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def grpc-sni-dial (node-with-server grpc-sni "203.0.113.41" "xray"))
  (def grpc-sni-xray (probe-config "xray" grpc-sni-dial 20010 "u" "p" "1.1.1.1"))
  (label-expect (nil? (at-in grpc-sni-dial [:transport :host])) "a tls name keeps an empty grpc host empty")
  (label-expect (nil? (get-in grpc-sni-xray [:outbounds 0 :streamSettings :grpcSettings :authority])) "xray grpc authority stays the tls name")
  (label-expect (= (get-in grpc-sni-xray [:outbounds 0 :streamSettings :tlsSettings :serverName]) "sni.example") "xray grpc keeps the other tls name")
  (def ws-sni @{:name "wssni" :protocol "vless" :server "ws.example" :port 443
                :tls @{:enable true :serverName "sni.example"}
                :transport @{:type "ws" :path "/ray" :host nil}
                :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def ws-sni-box (node-with-server ws-sni "203.0.113.42" "sing-box"))
  (def ws-sni-xray (node-with-server ws-sni "203.0.113.42" "xray"))
  (label-expect (= (at-in ws-sni-box [:transport :host]) "ws.example") "sing-box websocket still sends the hostname")
  (label-expect (nil? (at-in ws-sni-xray [:transport :host])) "xray websocket keeps the tls name")
  (def hu-sni @{:name "husni" :protocol "vless" :server "hu.example" :port 443
                :tls @{:enable true :serverName "sni.example"}
                :transport @{:type "httpupgrade" :path "/up" :host nil}
                :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (label-expect (nil? (at-in (node-with-server hu-sni "203.0.113.43" "sing-box") [:transport :host])) "sing-box httpupgrade keeps the tls name")
  (label-expect (nil? (at-in (node-with-server hu-sni "203.0.113.43" "xray") [:transport :host])) "xray httpupgrade keeps the tls name")
  (def hu @{:name "hu" :protocol "vless" :server "hu.example" :port 443
            :tls @{:enable true :serverName nil}
            :transport @{:type "httpupgrade" :path "/up" :host nil}
            :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def hu-dial (node-with-server hu "203.0.113.60"))
  (def hu-xray (probe-config "xray" hu-dial 20005 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in hu-xray [:outbounds 0 :streamSettings :httpupgradeSettings :host]) "hu.example") "xray httpupgrade host is its own field")
  (label-expect (nil? (get-in hu-xray [:outbounds 0 :streamSettings :httpupgradeSettings :headers])) "xray httpupgrade has no host header")
  (def quic @{:name "q" :protocol "vless" :server "quic.example" :port 443
              :tls @{:enable true :serverName "quic.example"}
              :transport @{:type "quic" :host nil}
              :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def quic-box (probe-config "sing-box" (node-with-server quic "203.0.113.50") 20004 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in quic-box [:outbounds 0 :transport :type]) "quic") "sing-box quic keeps the type")
  (label-expect (nil? (get-in quic-box [:outbounds 0 :transport :host])) "sing-box quic has no host field")
  (def h2 @{:name "h2" :protocol "vless" :server "h2.example" :port 443
            :transport @{:type "h2" :path "/h2" :host "h2.example"}
            :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def h2-box (probe-config "sing-box" h2 20006 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in h2-box [:outbounds 0 :transport :type]) "http") "sing-box renders h2 as http")
  (label-expect (= (get-in h2-box [:outbounds 0 :transport :host]) "h2.example") "sing-box h2 keeps the host")
  (label-expect (= (get-in h2-box [:outbounds 0 :transport :path]) "/h2") "sing-box h2 keeps the path")
  (def box-speaks (env-fn 'sing-speaks?))
  (label-expect (box-speaks h2) "sing-box speaks h2")
  (label-expect (not (box-speaks @{:name "h3" :protocol "vless" :transport @{:type "h3"}})) "sing-box omits h3")
  (def h2-tls @{:name "h2t" :protocol "vless" :server "h2.example" :port 443
                :tls @{:enable true :serverName "sni.example"}
                :transport @{:type "h2" :path "/h2" :host nil}
                :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def h2-tls-box (probe-config "sing-box" (node-with-server h2-tls "203.0.113.60") 20007 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in h2-tls-box [:outbounds 0 :transport :type]) "http") "tls h2 is http")
  (label-expect (nil? (get-in h2-tls-box [:outbounds 0 :transport :host])) "tls h2 leaves an empty host empty")
  (def http-open @{:name "hopen" :protocol "vless" :server "open.example" :port 80
                   :transport @{:type "http" :path "/" :host nil}
                   :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (label-expect (= (at-in (node-with-server http-open "203.0.113.61") [:transport :host]) "open.example") "plain http keeps the hostname")
  (def ws-long @{:name "wsl" :protocol "vless" :server "ws.example" :port 443
                 :transport @{:type "websocket" :path "/ws" :host "ws.example"}
                 :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def ws-long-box (probe-config "sing-box" ws-long 20008 "u" "p" "1.1.1.1"))
  (label-expect (= (get-in ws-long-box [:outbounds 0 :transport :type]) "ws") "sing-box renders websocket as ws")
  (label-expect (= (get-in ws-long-box [:outbounds 0 :transport :headers :Host]) "ws.example") "websocket host is headers.Host")
  (def tcpn @{:name "tcpn" :protocol "vless" :server "tcp.example" :port 443
              :transport @{:type "tcp"}
              :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (label-expect (nil? (get-in (probe-config "sing-box" tcpn 20009 "u" "p" "1.1.1.1") [:outbounds 0 :transport])) "tcp emits no transport")
  (label-expect (box-speaks ws-long) "sing-box speaks websocket")
  (label-expect (box-speaks tcpn) "sing-box speaks tcp")
  (label-expect (not (box-speaks @{:name "x" :protocol "vless" :transport @{:type "xhttp"}})) "sing-box omits xhttp")
  (label-expect (not (box-speaks @{:name "s" :protocol "vless" :transport @{:type "splithttp"}})) "sing-box omits splithttp")
  (label-expect (not (box-speaks @{:name "k" :protocol "vless" :transport @{:type "kcp"}})) "sing-box omits kcp")
  (label-expect (not (box-speaks @{:name "m" :protocol "vless" :transport @{:type "mkcp"}})) "sing-box omits mkcp")
  (def speaks (env-fn 'xray-speaks?))
  (label-expect (speaks ws) "xray speaks websocket")
  (label-expect (speaks grpc) "xray speaks grpc")
  (label-expect (not (box-speaks @{:name "g" :protocol "vless" :transport @{:type "grpc" :mode "multi"}})) "sing-box omits grpc multi")
  (label-expect (box-speaks @{:name "g" :protocol "vless" :transport @{:type "grpc" :mode "gun"}}) "sing-box speaks grpc gun")
  (label-expect (speaks @{:name "g" :protocol "vless" :transport @{:type "grpc" :mode "multi"}}) "xray speaks grpc multi")
  (label-expect (not (speaks @{:name "g" :protocol "vless" :transport @{:type "grpc" :mode "other"}})) "xray omits an unknown grpc mode")
  (def multi @{:name "gm" :protocol "vmess" :server "grpc.example" :port 443
               :tls @{:enable true :serverName "sni.example"}
               :transport @{:type "grpc" :serviceName "GunService" :host "auth.example" :mode "multi"}
               :vmess @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811" :security "auto" :alterId 0}})
  (def multi-xray ((env-fn 'xray-outbound) multi))
  (label-expect (= (get-in multi-xray [:streamSettings :grpcSettings :multiMode]) true) "xray grpc multi sets multiMode")
  (label-expect (= (get-in multi-xray [:streamSettings :grpcSettings :serviceName]) "GunService") "xray grpc multi keeps the service name")
  (label-expect (box-speaks @{:name "q" :protocol "vless" :transport @{:type "quic"}}) "sing-box speaks plain quic")
  (label-expect (not (box-speaks @{:name "q" :protocol "vless" :transport @{:type "quic" :key "quic-key"}})) "sing-box omits a quic key")
  (label-expect (not (box-speaks @{:name "q" :protocol "vless" :transport @{:type "quic" :headerType "srtp"}})) "sing-box omits a quic header")
  (label-expect (not (speaks quic)) "xray omits quic")
  (def xh @{:name "xh" :protocol "vless" :server "xh.example" :port 443
            :transport @{:type "xhttp" :path "/xh" :host "xh.example" :mode "stream-up"
                         :extra {:xPaddingBytes "100-1000"}}
            :vless @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (def xh-xray ((env-fn 'xray-outbound) xh))
  (label-expect (speaks xh) "xray speaks xhttp stream-up")
  (label-expect (= (get-in xh-xray [:streamSettings :xhttpSettings :mode]) "stream-up") "xray xhttp keeps the mode")
  (label-expect (= (get-in xh-xray [:streamSettings :xhttpSettings :extra :xPaddingBytes]) "100-1000") "xray xhttp keeps extra")
  (label-expect (not (speaks @{:name "xh" :protocol "vless" :transport @{:type "xhttp" :mode "other"}})) "xray omits an unknown xhttp mode")
  (label-expect (not (speaks @{:name "xh" :protocol "vless" :transport @{:type "xhttp" :extra "not-json"}})) "xray omits a bad xhttp extra")
  (label-expect (not (speaks @{:name "h" :protocol "vless" :transport @{:type "http"}})) "xray omits http")
  (label-expect (not (speaks @{:name "h2" :protocol "vless" :transport @{:type "h2"}})) "xray omits h2")
  (label-expect (not (speaks @{:name "h3" :protocol "vless" :transport @{:type "h3"}})) "xray omits h3")
  (label-expect (speaks @{:name "x" :protocol "vless" :transport @{:type "xhttp"}}) "xray speaks xhttp")
  (label-expect (speaks @{:name "k" :protocol "vless" :transport @{:type "kcp"}}) "xray speaks kcp")
  (label-expect (speaks @{:name "k" :protocol "vless" :transport @{:type "kcp" :headerType "none"}}) "xray speaks kcp header none")
  (label-expect (not (speaks @{:name "k" :protocol "vless" :transport @{:type "kcp" :seed "s"}})) "xray omits seeded kcp")
  (label-expect (not (speaks @{:name "k" :protocol "vless" :transport @{:type "kcp" :headerType "srtp"}})) "xray omits kcp header")
  (def literal @{:name "i" :protocol "vmess" :server "203.0.113.10" :port 443
                 :tls @{:enable true :serverName nil}
                 :vmess @{:uuid "b831381d-6324-4d53-ad4f-8cda48b30811"}})
  (label-expect (nil? (at-in (node-with-server literal "203.0.113.10") [:tls :serverName])) "an address does not become the tls name")
  (def dump (os/getenv "JANUS_PROBE_CONFIG"))
  (when dump (spit dump (json-encode cfg)))
  (def xdump (os/getenv "JANUS_XRAY_PROBE_CONFIG"))
  (when xdump (spit xdump (json-encode xcfg)))
  (def wsdump (os/getenv "JANUS_WS_PROBE_CONFIG"))
  (when wsdump (spit wsdump (json-encode ws-box)))
  (def wxdump (os/getenv "JANUS_WS_XRAY_PROBE_CONFIG"))
  (when wxdump (spit wxdump (json-encode ws-xray)))
  (def grpc-dump (os/getenv "JANUS_GRPC_PROBE_CONFIG"))
  (when grpc-dump (spit grpc-dump (json-encode grpc-box)))
  (def grpc-xdump (os/getenv "JANUS_GRPC_XRAY_PROBE_CONFIG"))
  (when grpc-xdump (spit grpc-xdump (json-encode grpc-xray)))
  (def hu-xdump (os/getenv "JANUS_HU_XRAY_PROBE_CONFIG"))
  (when hu-xdump (spit hu-xdump (json-encode hu-xray)))
  (def kept (keep-current @{"stay" 40 "gone" 5} @{"stay" true}))
  (label-expect (and (= (get kept "stay") 40) (nil? (get kept "gone"))) "departed latency is dropped")
  (label-expect (stamp-due? nil 1000 5000) "missing stamp is due")
  (label-expect (not (stamp-due? 1000 1000 5000)) "fresh stamp waits")
  (label-expect (stamp-due? 990 1000 5000) "old stamp is due")
  (label-expect (= probe-workers 16) "sixteen probes at once")
  (label-expect (= (next-port 20000) 20001) "port steps")
  (label-expect (= (next-port 32767) 20000) "port wraps")
  (label-expect (< (random-port) 32768) "a probe port stays below the ephemeral range")
  (def assigned (assign-ports [:a :b :c] 32766 (fn [node] (not= node :b))))
  (label-expect (= (length (in assigned 0)) 2) "assign skips a node that waits")
  (label-expect (= (in (in (in assigned 0) 0) 1) 32766) "first port is the start")
  (label-expect (= (in (in (in assigned 0) 1) 1) 32767) "second port steps")
  (label-expect (= (in assigned 1) 20000) "the next port wraps")
  (check-probe-workers)
  (check-probe-resolve)
  (label-expect (full-probe? true false) "force is a full run")
  (label-expect (not (full-probe? false false)) "a fresh stamp is not a full run")
  (label-expect (full-probe? false true) "a due stamp is a full run")
  (label-expect (probe-node? true @{"a" 3000} "a" stored-number?) "a full run probes a stored timeout")
  (label-expect (not (probe-node? false @{"a" 3000} "a" stored-number?)) "a stored timeout waits")
  (label-expect (probe-node? false @{"a" 3000} "b" stored-number?) "a node with no latency entry is probed")
  (label-expect (not (probe-node? false @{"a" false} "a" stored-entry?)) "a stored http mark waits")
  (label-expect (probe-node? false @{"a" false} "b" stored-entry?) "an http label with no entry is probed")
  (def http-row @{"keep" true})
  (record-http http-row "keep" nil)
  (label-expect (= (get http-row "keep") false) "no status clears a set mark")
  (record-http http-row "new" nil)
  (label-expect (= (get http-row "new") false) "no status stores a cleared mark")
  (record-http http-row "new" 204)
  (label-expect (= (get http-row "new") true) "204 stores the http mark")
  (record-http http-row "new" 503)
  (label-expect (= (get http-row "new") false) "503 clears the http mark")
  (put http-row "keep" true)
  (finish-http http-row "keep" (readiness-failure "bind: address already in use"))
  (label-expect (= (get http-row "keep") true) "a bind failure keeps the http mark")
  (put http-row "keep" true)
  (finish-http http-row "keep" (shared-listen (string "   4: 0100007F:4E20 00000000:0000 0A 0 0 0A 0 0 0 0 1 1\n" "   5: 0100007F:4E20 00000000:0000 0A 0 0 0A 0 0 0 0 1 1\n") 20000))
  (label-expect (= (get http-row "keep") true) "a shared listen keeps the http mark")
  (put http-row "keep" true)
  (finish-http http-row "keep" (readiness-failure "unknown transport type: h2"))
  (label-expect (= (get http-row "keep") false) "a rejected config clears the http mark")
  (put http-row "keep" true)
  (finish-http http-row "keep" @{:kind :harness :detail "curl did not start"})
  (label-expect (= (get http-row "keep") false) "a harness failure clears the http mark")
  (label-expect (match-constraint? "bool" "flag" false @{"not" true} @{}) "present false matches not true")
  (label-expect (not (match-constraint? "bool" "flag" true @{"not" true} @{})) "present true fails not true")
  (label-expect (not (match-constraint? "bool" "flag" nil @{"not" true} @{})) "absent bool fails a key not")
  (label-expect (not (match-constraint? "number" "latency" 50 @{"not" @{"below" 100}} @{})) "number not inverts below")
  (def addr (ipv6-bytes "2001:db8::1"))
  (label-expect (= (host-text "[2001:db8::1]") "2001:db8::1") "brackets strip")
  (label-expect (and addr (= (length addr) 16) (= (get (bytes addr) 0) 0x20) (= (get (bytes addr) 1) 0x01)) "ipv6 parses")
  (label-expect (nil? (ipv6-bytes "gg")) "bad ipv6 is rejected")
  (label-expect (bits-hit? (ipv6-bytes "2001:db8::1") (ipv6-bytes "2001:db8::") 32) "ipv6 prefix hits")
  (label-expect (not (bits-hit? (ipv6-bytes "2001:db9::1") (ipv6-bytes "2001:db8::") 32)) "ipv6 prefix misses")
  (def v4-path (string "/tmp/janus-label-v4-" (os/time) ".dat"))
  (def v6-path (string "/tmp/janus-label-v6-" (os/time) ".dat"))
  (spit v4-path (unhex "0a0e0a026a7012080a04cb0071001018"))
  (def v6-ip (ipv6-bytes "2001:db8::"))
  (def cidr (pb-cat (pb-ld 1 v6-ip) (pb-var 2 32)))
  (def entry (pb-cat (pb-ld 1 "jp") (pb-ld 2 cidr)))
  (spit v6-path (pb-ld 1 entry))
  (label-expect (= (geoip-lookup v4-path "203.0.113.10") "jp") "ipv4 geoip")
  (label-expect (nil? (geoip-lookup v4-path "198.51.100.8")) "ipv4 miss")
  (def v4-bucket (get ((geoip-buckets v4-path) :v4) 203))
  (label-expect (and (string? v4-bucket) (not (array? v4-bucket))) "ipv4 bucket is a flat string")
  (label-expect (= (length v4-bucket) 7) "ipv4 record is 7 bytes")
  (label-expect (= (geoip-lookup v4-path "::ffff:203.0.113.10") "jp") "v4-mapped geoip")
  (label-expect (= (geoip-lookup v6-path "2001:db8::1") "jp") "ipv6 geoip")
  (label-expect (nil? (geoip-lookup v6-path "2001:db9::1")) "ipv6 miss")
  (def v6-bucket (get ((geoip-buckets v6-path) :v6) 0x20))
  (label-expect (and (string? v6-bucket) (= (length v6-bucket) 19)) "ipv6 record is 19 bytes")
  (def longer (string "/tmp/janus-label-long-" (os/time) ".dat"))
  (def us (pb-cat (pb-ld 1 "US") (pb-ld 2 (pb-cat (pb-ld 1 (string/from-bytes 10 0 0 0)) (pb-var 2 8)))))
  (def jp (pb-cat (pb-ld 1 "jp") (pb-ld 2 (pb-cat (pb-ld 1 (string/from-bytes 10 1 2 0)) (pb-var 2 24)))))
  (spit longer (pb-cat (pb-ld 1 us) (pb-ld 1 jp)))
  (label-expect (= (geoip-lookup longer "10.1.2.3") "jp") "longest prefix wins")
  (label-expect (= (geoip-lookup longer "10.9.0.1") "us") "shorter prefix still matches")
  (def wide (string "/tmp/janus-label-wide-" (os/time) ".dat"))
  (def de (pb-cat (pb-ld 1 "de") (pb-ld 2 (pb-cat (pb-ld 1 (string/from-bytes 10 0 0 0)) (pb-var 2 7)))))
  (spit wide (pb-ld 1 de))
  (label-expect (= (geoip-lookup wide "11.1.2.3") "de") "prefix under 8 covers the next byte")
  (label-expect (nil? (geoip-lookup wide "12.0.0.1")) "prefix under 8 stops at its range")
  (def skip (string "/tmp/janus-label-skip-" (os/time) ".dat"))
  (def abc (pb-cat (pb-ld 1 "abc") (pb-ld 2 (pb-cat (pb-ld 1 (string/from-bytes 198 51 100 0)) (pb-var 2 24)))))
  (spit skip (pb-ld 1 abc))
  (label-expect (nil? (geoip-lookup skip "198.51.100.8")) "a code that is not two letters is skipped")
  (label-expect (= (length (get ((geoip-buckets skip) :v4) 198)) 0) "a long code stores no record")
  (def many (string "/tmp/janus-label-many-" (os/time) ".dat"))
  (def body @"")
  (for n 0 32
    (def entry (pb-cat (pb-ld 1 "jp") (pb-ld 2 (pb-cat (pb-ld 1 (string/from-bytes 203 0 n 0)) (pb-var 2 24)))))
    (buffer/push-string body (pb-ld 1 entry)))
  (spit many body)
  (def many-bucket (get ((geoip-buckets many) :v4) 203))
  (label-expect (and (string? many-bucket) (= (length many-bucket) (* 32 7))) "ipv4 prefixes stay packed")
  (label-expect (= (geoip-lookup many "203.0.7.9") "jp") "packed table still matches")
  (label-expect (= (sibling-path "/var/lib/janus/engine/latency.json" "probe-stamp.json")
                   "/var/lib/janus/engine/probe-stamp.json")
                "sibling-path keeps the absolute directory")
  (label-expect (= (sibling-path "latency.json" "probe-stamp.json") "probe-stamp.json")
                "sibling-path keeps a relative file")
  (label-expect (= (parent-dir "/var/lib/janus/engine/latency.json") "/var/lib/janus/engine")
                "parent-dir keeps the absolute directory")
  (label-expect (= (parent-dir "/latency.json") "/") "parent-dir of a root file is /")
  (label-expect (= (parent-dir "latency.json") ".") "parent-dir of a bare name is .")
  (def bad (string "/tmp/janus-label-bad-" (os/time) ".json"))
  (spit bad "{\"a\":12")
  (label-expect (nil? (read-json-file bad)) "a cache that does not parse is missing")
  (os/rm bad)
  (def atomic (string "/tmp/janus-label-atomic-" (os/time) ".json"))
  (spit-atomic atomic "{\"a\":1}")
  (label-expect (= (get (read-json-file atomic) "a") 1) "atomic cache reads back")
  (os/rm atomic)
  (os/rm v4-path)
  (os/rm v6-path)
  (os/rm longer)
  (os/rm wide)
  (os/rm skip)
  (os/rm many)
  (print "ok"))
