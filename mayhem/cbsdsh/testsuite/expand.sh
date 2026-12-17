x=hello y="a b c" n=7
echo "${x}" "${#x}" "${x%l*}" "${x#h}" "${x##*l}" "${z:-dflt}" "${n:+set}"
set -- $y
echo "$#" "$2" "$*"
echo $((n * 6 + (n % 4) - (1 << 3))) $(( n > 3 ? 100 : 200 )) $((0x1f ^ 7))
echo "$(echo nested $(echo deep))" `echo back`
IFS=:; v="p:q:r"; for i in $v; do printf '[%s]' "$i"; done; echo
