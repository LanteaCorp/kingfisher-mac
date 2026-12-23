brand="${BRAND:-kingfisher}"
brand_file="Brand/$brand.xcconfig"
[ -f "$repo/$brand_file" ] || { echo "error: no $brand_file" >&2; exit 1; }
brand_setting() { sed -n "s/^$1 *= *//p" "$repo/$brand_file" | sed 's/[[:space:]]*$//'; }
brand_name="$(brand_setting BRAND_NAME)"
brand_slug="$(brand_setting BRAND_SLUG)"
