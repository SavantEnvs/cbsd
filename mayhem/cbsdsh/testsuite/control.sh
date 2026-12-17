f() { local r=$1; shift; echo "f:$r:$#"; return 3; }
f one two three; echo "rc=$?"
i=0; while [ $i -lt 3 ]; do i=$((i+1)); case $i in 1) echo one;; 2|3) echo "two-or-three $i";; esac; done
for w in alpha beta; do if [ "$w" = beta ]; then break; fi; echo "w=$w"; done
{ echo grouped; } && echo and || echo or
( exit 4 ); echo "sub=$?"
cat <<EOT
heredoc $i ${w}
EOT
cat <<'EOT'
literal $i
EOT
