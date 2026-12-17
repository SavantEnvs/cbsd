alias hi='echo alias-hi'
eval 'hi'
printf '%05d|%-4s|%x\n' 42 ab 255
read a b <<EOT
first second third
EOT
echo "a=$a b=$b"
trap 'echo trapped' EXIT
set -u; unset q; echo ${q-unset}
getopts ab: opt -b val; echo "$opt $OPTARG"
