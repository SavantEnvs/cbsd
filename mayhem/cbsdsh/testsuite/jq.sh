jq -n '{"a":[1,2,{"b":"c"}]} | .a[2].b'
jq -n -c '[range(0;5)] | map(. * 2)'
jq -n --arg k v '{($k): 1}' -c
