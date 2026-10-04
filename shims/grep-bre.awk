# BRE -> Rust-regex translator (v1). POSIX awk ONLY: substr/index/length,
# ENVIRON, sprintf %c. No gensub, no match() arrays, no intervals,
# no gawk extensions. Must run under mawk (asserted by tests/smoke.sh).
#
# Input : SHIM_BRE_PATTERN (env). Mode: SHIM_ERE_MODE=1 validates an ERE
#         pattern for safe pass-through instead of translating.
# Output: translated pattern on stdout, exit 0.
#         On anything untranslatable: nothing on stdout, reason on stderr,
#         exit 3 (caller falls back to native grep).
# Usage : SHIM_BRE_PATTERN="$pat" awk -f grep-bre.awk </dev/null

function fail(msg) {
  print "reject: " msg > "/dev/stderr"
  exit 3
}

function is_digit(c) {
  return (c >= "0" && c <= "9")
}

function cpos(c,   i, chars) {
  chars = ""
  for (i = 33; i <= 126; i++)
    chars = chars sprintf("%c", i)
  return index(chars, c)
}

# End index of the POSIX bracket expression starting at s (1-based),
# or 0 if unterminated. A leading ^ and a first ] are literals.
# [:class:] spans are skipped atomically.
function bracket_end(p, s,   j, k, rest) {
  j = s + 1
  if (substr(p, j, 1) == "^")
    j++
  if (substr(p, j, 1) == "]")
    j++
  while (j <= len) {
    if (substr(p, j, 1) == "[" && substr(p, j + 1, 1) == ":") {
      rest = substr(p, j + 2)
      k = index(rest, ":]")
      if (k == 0)
        return 0
      j = j + 2 + k + 1
      continue
    }
    if (substr(p, j, 1) == "]")
      return j
    j++
  }
  return 0
}

# Validate one bracket expression's text (btext includes the [ ]).
# Rejects everything Rust reads differently from POSIX: backslashes,
# [= =] / [. .], stray [, && -- ~~, descending ranges.
function check_bracket(btext,   inner, tmp, p, q, rest, s, n, k, l, r) {
  if (index(btext, "[=") > 0)
    fail("collating/equivalence [= in " btext)
  if (index(btext, "[.") > 0)
    fail("collating symbol [. in " btext)
  if (index(btext, "\\") > 0)
    fail("backslash in bracket " btext)
  if (index(btext, "&&") > 0 || index(btext, "--") > 0 || index(btext, "~~") > 0)
    fail("rust class operator in " btext)
  # every [ must open a [:class:]; anything else is rejected
  inner = substr(btext, 2)
  tmp = inner
  while (index(tmp, "[") > 0) {
    p = index(tmp, "[")
    if (substr(tmp, p + 1, 1) != ":")
      fail("stray [ in " btext)
    rest = substr(tmp, p + 2)
    q = index(rest, ":]")
    if (q == 0)
      fail("unterminated [: in " btext)
    tmp = substr(tmp, 1, p - 1) substr(rest, q + 2)
  }
  # descending-range guard: '-' between two alnums must ascend
  s = substr(btext, 2)
  if (substr(s, 1, 1) == "^")
    s = substr(s, 2)
  if (substr(s, 1, 1) == "]")
    s = substr(s, 2)
  s = substr(s, 1, length(s) - 1)
  n = length(s)
  for (k = 2; k < n; k++) {
    if (substr(s, k, 1) == "-") {
      l = substr(s, k - 1, 1)
      r = substr(s, k + 1, 1)
      if (l == "[" || l == ":" || r == ":")
        continue
      if (cpos(l) == 0 || cpos(r) == 0)
        continue
      if (cpos(l) > cpos(r))
        fail("descending range " l "-" r " in " btext)
    }
  }
}

function translate_bre(   i, out, atom, branch, depth, lastq, c, n, be, btext, j, num, num2, rest) {
  out = ""
  i = 1
  atom = 0
  branch = 1
  depth = 0
  lastq = 0
  while (i <= len) {
    c = substr(pattern, i, 1)
    if (c == "[") {
      be = bracket_end(pattern, i)
      if (be == 0)
        fail("unterminated bracket")
      btext = substr(pattern, i, be - i + 1)
      check_bracket(btext)
      out = out btext
      i = be + 1
      atom = 1
      branch = 0
      lastq = 0
      continue
    }
    if (c == "\\") {
      n = substr(pattern, i + 1, 1)
      if (n == "|") {
        if (atom == 0)
          fail("leading \\| (empty branch)")
        if (i + 2 > len || substr(pattern, i + 2, 2) == "\\)")
          fail("trailing \\| (empty branch)")
        out = out "|"
        i += 2
        atom = 0
        branch = 1
        lastq = 0
        continue
      }
      if (n == "(") {
        out = out "("
        depth++
        i += 2
        atom = 0
        branch = 1
        lastq = 0
        continue
      }
      if (n == ")") {
        if (depth == 0)
          fail("unmatched \\)")
        out = out ")"
        depth--
        i += 2
        atom = 1
        branch = 0
        lastq = 0
        continue
      }
      if (n == "+") {
        if (atom == 0)
          fail("\\+ without atom")
        if (lastq)
          fail("\\+ after quantifier (possessive)")
        out = out "+"
        i += 2
        atom = 1
        branch = 0
        lastq = 1
        continue
      }
      if (n == "?") {
        if (atom == 0)
          fail("\\? without atom")
        out = out "?"
        i += 2
        atom = 1
        branch = 0
        lastq = 1
        continue
      }
      if (n == "{") {
        if (atom == 0)
          fail("\\{ without atom")
        if (lastq)
          fail("\\{ after quantifier")
        j = i + 2
        num = ""
        while (j <= len && is_digit(substr(pattern, j, 1))) {
          num = num substr(pattern, j, 1)
          j++
        }
        if (num == "")
          fail("non-interval \\{")
        num2 = ""
        if (substr(pattern, j, 1) == ",") {
          j++
          while (j <= len && is_digit(substr(pattern, j, 1))) {
            num2 = num2 substr(pattern, j, 1)
            j++
          }
        }
        if (substr(pattern, j, 2) != "\\}")
          fail("non-interval \\{")
        out = out "{" num
        if (substr(pattern, i + 2 + length(num), 1) == ",") {
          out = out ","
          if (num2 != "")
            out = out num2
        }
        out = out "}"
        i = j + 2
        atom = 1
        branch = 0
        lastq = 1
        continue
      }
      if (n == "." || n == "*" || n == "[" || n == "]" || n == "\\" || n == "^" || n == "$") {
        out = out "\\" n
        i += 2
        atom = 1
        branch = 0
        lastq = 0
        continue
      }
      fail("untranslatable escape \\" n)
    }
    if (c == "^") {
      if (branch) {
        out = out "^"
        branch = 0
      } else {
        out = out "\\^"
      }
      i++
      atom = 0
      lastq = 0
      continue
    }
    if (c == "$") {
      rest = substr(pattern, i + 1)
      if (i == len || substr(rest, 1, 2) == "\\)" || substr(rest, 1, 2) == "\\|") {
        out = out "$"
        atom = 0
      } else {
        out = out "\\$"
        atom = 1
      }
      i++
      branch = 0
      lastq = 0
      continue
    }
    if (c == "*") {
      if (atom == 0) {
        out = out "\\*"
        i++
        atom = 1
        branch = 0
        lastq = 0
        continue
      }
      if (lastq)
        fail("repetition of repetition")
      out = out "*"
      i++
      atom = 1
      branch = 0
      lastq = 1
      continue
    }
    if (c == "+" || c == "?" || c == "|" || c == "(" || c == ")" || c == "{" || c == "}") {
      out = out "\\" c
      i++
      atom = 1
      branch = 0
      lastq = 0
      continue
    }
    out = out c
    i++
    atom = 1
    branch = 0
    lastq = 0
  }
  if (depth != 0)
    fail("unclosed group")
  print out
}

# ERE validation: ERE syntax already matches Rust for clean patterns;
# reject the constructs measured (or known) to differ, plus anything
# that needs a semantic decision we have not measured.
function validate_ere(   i, n, c, nx, be, btext, prev2) {
  if (substr(pattern, 1, 1) == "*")
    fail("ERE leading *")
  if (index(pattern, "(*") > 0 || index(pattern, "|*") > 0 || index(pattern, "{*") > 0)
    fail("ERE *-after-opener")
  i = 1
  n = len
  prev2 = ""
  while (i <= n) {
    c = substr(pattern, i, 1)
    if (c == "[") {
      be = bracket_end(pattern, i)
      if (be == 0)
        fail("ERE unterminated bracket")
      btext = substr(pattern, i, be - i + 1)
      check_bracket(btext)
      i = be + 1
      prev2 = "a"
      continue
    }
    if (c == "\\") {
      nx = substr(pattern, i + 1, 1)
      if (nx == "")
        fail("ERE trailing backslash")
      if ((nx >= "A" && nx <= "Z") || (nx >= "a" && nx <= "z") || (nx >= "0" && nx <= "9") || nx == "<" || nx == ">")
        fail("ERE risky escape \\" nx)
      i += 2
      prev2 = "a"
      continue
    }
    if (c == "*" || c == "+" || c == "?") {
      if (prev2 == "q")
        fail("ERE stacked quantifier " prev2 c)
      if (c == "*" && (prev2 == "" || prev2 == "(" || prev2 == "|"))
        fail("ERE * without atom")
      prev2 = "q"
      i++
      continue
    }
    if (c == "(" || c == "|") {
      prev2 = c
      i++
      continue
    }
    if (c == "{") {
      prev2 = "a"
      i++
      continue
    }
    prev2 = "a"
    i++
  }
}

BEGIN {
  pattern = ENVIRON["SHIM_BRE_PATTERN"]
  len = length(pattern)
  if (ENVIRON["SHIM_ERE_MODE"] == "1") {
    validate_ere()
    print pattern
  } else {
    translate_bre()
  }
}
