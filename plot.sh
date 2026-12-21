#!/bin/sh

set -u

unstable=0
if test "${1:-}" = --unstable
then
	unstable=1
	shift
fi
case "${1:-}" in
-h|--help)
	echo "usage: $0 [--unstable] [output-directory]"
	exit 0
	;;
esac
test $# -le 1 || { echo "usage: $0 [--unstable] [output-directory]" >&2; exit 1; }
case "$0" in
*/*) root=${0%/*} ;;
*) root=. ;;
esac
root=$(CDPATH='' cd "$root" && pwd) || exit 1
repository=https://github.com/crownengine/stats.crownengine.org
output=${1:-$root/site}
data_directory=$root/data
xlabel=Release
builds='stable releases'
page_title='Crown Engine build sizes — Stable releases'
page_url=https://stats.crownengine.org/
site_path=.
if test "$unstable" -eq 1
then
	output=${1:-$root/site/unstable}
	data_directory=$data_directory/unstable
	xlabel=Build
	builds='nightly builds'
	page_title='Crown Engine build sizes — Nightly builds'
	page_url=${page_url}unstable/
	site_path=..
fi
data_path=${data_directory#"$root"/}
mkdir -p "$output/plots" "$root/trash" || exit 1
output=$(CDPATH='' cd "$output" && pwd) || exit 1
work=$(mktemp -d "$root/trash/plot.XXXXXX") || exit 1
trap 'rm -rf "$work"' 0
trap 'exit 130' 1 2 3 15
mkdir "$work/plots" || exit 1
LC_ALL=C
export LC_ALL

release_index=$data_directory/releases.csv
if test ! -s "$release_index"
then
	test "$unstable" -eq 1 || { echo 'error: no release data' >&2; exit 1; }
	printf 'release\n' >"$work/empty.csv" || exit 1
	release_index=$work/empty.csv
fi
if test "$unstable" -eq 1
then
	tail -n 20 "$release_index" >"$work/recent.csv" || exit 1
	release_index=$work/recent.csv
fi
command -v gnuplot >/dev/null 2>&1 || { echo 'error: gnuplot is required' >&2; exit 1; }

index=0
: >"$work/releases.tsv"
: >"$work/measurements.tsv"
while IFS= read -r release
do
	test "$release" != release || continue
	release=${release#\"}
	release=${release%\"}
	version=${release#v}
	if test "$unstable" -eq 0 && test "${version%%.*}" = 0
	then
		version=${version#*.}
		test "${version%%.*}" -ge 48 || continue
	fi
	index=$((index + 1))
	printf '%s\t%s\n' "$index" "$release" >>"$work/releases.tsv" || exit 1
	for csv in "$data_directory/$release/archives.csv" "$data_directory/$release/binaries.csv"
	do
		test -f "$csv" || continue
		awk -F, -v release_index="$index" -v release="$release" '
			function package(name, format) {
				format = name
				sub(/^.*\./, "", format)
				if (name ~ /\.tar\.gz$/) format = "tar.gz"
				if (name ~ /\.tar\.xz$/) format = "tar.xz"
				if (name ~ /\.tar\.bz2$/) format = "tar.bz2"
				sub(/\.(tar\.(gz|xz|bz2)|tgz|tar|zip|AppImage|appimage)$/, "", name)
				if (match(name, /-(linux|windows|android|html5|macos|osx)-[^-]+$/))
					name = substr(name, RSTART + 1)
				else
					sub(/^crown-[^-]+-/, "", name)
				return name "-" format
			}
			NR == 1 { archives = ($2 == "url"); next }
			{
				for (i = 1; i <= NF; ++i) gsub(/^"|"$/, "", $i)
				if (!archives && $4 != "release") next
				series = package($1)
				if (archives) {
					printf "%d\t%s\tarchives\t%s-compressed\t%s\n", release_index, release, series, $(NF - 1)
					printf "%d\t%s\tarchives\t%s-uncompressed\t%s\n", release_index, release, series, $NF
				} else if ($3 == "runtime") {
					printf "%d\t%s\truntime-%s\t%s\t%s\n", release_index, release, $4, $2, $5
				} else {
					printf "%d\t%s\t%s\t%s\t%s\n", release_index, release, $3, $2, $5
				}
			}
		' "$csv" >>"$work/measurements.tsv" || exit 1
	done
	for csv in "$data_directory/$release/deployments/"*.csv
	do
		test -f "$csv" || continue
		platform=${csv##*/}
		platform=${platform%.csv}
		awk -F, -v release_index="$index" -v release="$release" -v platform="$platform" '
			NR > 1 && $2 == "\"release\"" {
				printf "%d\t%s\tdeployment\t%s\t%s\n", release_index, release, platform, $3
			}
		' "$csv" >>"$work/measurements.tsv" || exit 1
	done
done <"$release_index"
test "$unstable" -eq 1 || test -s "$work/measurements.tsv" || { echo 'error: no measurements' >&2; exit 1; }
sort -t "$(printf '\t')" -k3,3 -k4,4 -k1,1n "$work/measurements.tsv" >"$work/sorted.tsv" || exit 1

awk -F '\t' -v directory="$work" -v xlabel="$xlabel" '
	FNR == NR { labels[$1] = $2; releases = $1; next }
	{
		plot = $3
		series = $4
		if (!seen[plot, series]++) columns[plot, ++count[plot]] = series
		values[plot, $1, series] = $5
	}
	END {
		for (plot in count) {
			file = directory "/" plot ".tsv"
			printf "%s", xlabel >file
			for (column = 1; column <= count[plot]; ++column)
				printf "\t%s", columns[plot, column] >file
			printf "\n" >file
			for (release = 1; release <= releases; ++release) {
				printf "%s", labels[release] >file
				for (column = 1; column <= count[plot]; ++column) {
					key = plot SUBSEP release SUBSEP columns[plot, column]
					printf "\t%s", (key in values ? values[key] : "NaN") >file
				}
				printf "\n" >file
			}
			close(file)
		}
	}
' "$work/releases.tsv" "$work/sorted.tsv" || exit 1

# sRGB equivalents of crown-website's silver and cool-horizon color roles.
canvas='#050607'
surface='#121415'
line='#27292b'
grid='#505356'
ink='#f6f7f8'
muted='#b5b8ba'
brand='#71aaf4'

page_description="Compare runtime, editor, package, and empty project bundle sizes across $builds of Crown Engine."
cat >"$work/head.html" <<-EOF
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$page_title</title>
<meta name="description" content="$page_description">
<link rel="canonical" href="$page_url">
<meta property="og:type" content="website">
<meta property="og:title" content="$page_title">
<meta property="og:description" content="$page_description">
<meta property="og:url" content="$page_url">
EOF
cat >"$work/index.html" <<-EOF
<!-- Google tag (gtag.js) -->
<script async src="https://www.googletagmanager.com/gtag/js?id=G-HBZD4B34QJ"></script>
<script>
  window.dataLayer = window.dataLayer || [];
  function gtag(){dataLayer.push(arguments);}
  gtag('js', new Date());

  gtag('config', 'G-HBZD4B34QJ');
</script>
<style>
html { color-scheme: dark; background: $canvas; color: $ink; font-family: "Inter Variable", Inter, system-ui, sans-serif; }
body { max-width: 1400px; margin: 2rem auto; padding: 0 1rem; text-align: center; font-size: 18px; line-height: 1.6; }
h1 { line-height: 1.2; }
p { color: $muted; }
a { color: $brand; }
figure { margin: 2rem 0 3rem; scroll-margin-top: 1rem; }
object { display: block; width: 100%; aspect-ratio: 16 / 9; box-sizing: border-box; background: $surface; border: 1px solid $line; border-radius: 0.5rem; }
figcaption { margin-top: 0.5rem; text-align: right; font-size: 1rem; }
figcaption a, footer a { white-space: nowrap; }
footer { margin-top: 2rem; padding-top: 1rem; border-top: 1px solid $line; color: $muted; font-size: 1rem; }
</style>
<h1>$page_title</h1>
<p><a href="$site_path/">Stable</a> · <a href="$site_path/unstable/">Nightly</a></p>
<p>Click a legend entry to toggle a series. Hover over a point for its size or the graph title for the measurement method.</p>
EOF

if test ! -s "$work/measurements.tsv"
then
	printf '<p>No unstable build data yet.</p>\n' >>"$work/index.html" || exit 1
fi
# Only qualify runtime links when multiple configurations are plotted.
set -- "$work"/runtime-*.tsv
for table in "$work"/deployment.tsv "$@" "$work"/editor.tsv "$work"/archives.tsv
do
	test -f "$table" || continue
	name=${table##*/}
	name=${name%.tsv}
	case "$name" in
	deployment)
		fragment=bundle
		title='Bundle Size'
		description='Release bundle of an empty project (samples/00-empty).'
		method='For release builds of samples/00-empty, we measure the APK on Android and sum the sizes of all regular files in other bundles.'
		;;
	runtime-*)
		fragment=runtime
		title='Runtime Size'
		if test "$#" -gt 1
		then
			fragment=$name
			title="Runtime Size (${name#runtime-})"
		fi
		description="Crown Runtime binaries in ${name#runtime-} configuration, excluding shared dependencies."
		method="We sum ${name#runtime-} runtime file sizes, excluding shared dependencies. Web builds include both WebAssembly and JavaScript files."
		;;
	editor)
		fragment=editor
		title='Editor Size'
		description='Crown Editor binaries, excluding shared dependencies.'
		method='We measure the release editor executable for each platform, excluding shared dependencies.'
		;;
	archives)
		fragment=packages
		title='Package Sizes'
		description='Full Crown package, compressed and extracted.'
		method='Compressed size is the size of the download. Uncompressed size is the sum of all regular file sizes after extraction.'
		;;
	esac
	cat >"$work/plot.gnuplot" <<-EOF
	set terminal svg size 1600,900 dynamic mouse standalone enhanced font 'sans-serif,18' background '$surface'
	set output '$name.svg'
	set title "$title\n{/=16 $description}" enhanced font ',24' textcolor rgb '$ink'
	set datafile separator '\t'
	set datafile columnheaders
	set datafile missing 'NaN'
	set xlabel '$xlabel' noenhanced textcolor rgb '$muted'
	set ylabel "Size (MiB)\n{/=14 Lower is better}" enhanced textcolor rgb '$muted'
	set yrange [0:*]
	set lmargin at screen 0.07
	set rmargin at screen 0.97
	set bmargin at screen 0.18
	set tmargin at screen 0.86
	set border linecolor rgb '$muted'
	set grid ytics linecolor rgb '$grid' linewidth 1.2 dashtype 3
	set xtics noenhanced rotate by -60 font ',13' textcolor rgb '$muted'
	set ytics noenhanced textcolor rgb '$muted'
	set key inside left top vertical Left reverse opaque fc rgb '$surface' box linecolor rgb '$grid' linewidth 1 samplen 2.5 spacing 1.1 offset 1,-1 noenhanced font ',17' textcolor variable
	EOF
	# Keep platform colors consistent across plots; distinguish related series by line style.
	awk -F '\t' -v brand="$brand" '
		NR == 1 {
			for (column = 2; column <= NF; ++column) {
				series = $column
				color = brand
				if (series ~ /^android/) color = "#3ddc84"
				else if (series ~ /^linux/) color = "#fcc624"
				else if (series ~ /^windows/) color = "#00a4ef"
				else if (series ~ /^wasm/) color = "#9f8cff"
				else if (series ~ /^html5/) color = "#f06529"
				else if (series ~ /^(macos|osx)/) color = "#b5b8ba"
				dash = (series ~ /-uncompressed$/ ? 2 : 1)
				point = 7
				if (series ~ /^(android-arm64|wasm64)$/) {
					dash = 3
					point = 9
				}
				printf "set style line %d linecolor rgb \"%s\" linewidth 3 dashtype %d pointtype %d pointsize 0.7\n", column - 1, color, dash, point
			}
			exit
		}
	' "$table" >>"$work/plot.gnuplot" || exit 1
	printf "plot for [c=2:*] '%s.tsv' using 0:(column(c)/1048576.0):xticlabels(1) with linespoints linestyle (c - 1) title columnheader(c), for [c=2:*] '%s.tsv' using 0:(column(c)/1048576.0):(sprintf('%%.2f MiB', column(c)/1048576.0)) with labels hypertext point pointtype 7 pointsize 0.9 linecolor rgb '#ff000000' font 'sans-serif,18' notitle\n" \
		"$name" "$name" >>"$work/plot.gnuplot" || exit 1
	# Render the first chart as a static preview for shared links.
	if test ! -f "$work/plots/preview.png"
	then
		cat >>"$work/plot.gnuplot" <<-EOF
		set terminal pngcairo size 1600,840 font 'sans-serif,14' background '$surface'
		set output 'plots/preview.png'
		set title "$page_title\n{/=16 $title}" offset 0,1.6 font ',24' textcolor rgb '$ink'
		set tmargin at screen 0.78
		set rmargin at screen 0.95
		set bmargin
		unset xlabel
		set xtics rotate by -70 font ',10'
		set key at screen 0.51,0.86 center top horizontal nobox offset 0,0 font ',15'
		replot
		EOF
		cat >>"$work/head.html" <<-EOF
		<meta property="og:image" content="${page_url}plots/preview.png">
		<meta property="og:image:alt" content="Crown Engine $title across $builds">
		<meta name="twitter:card" content="summary_large_image">
		<meta name="twitter:image" content="${page_url}plots/preview.png">
		EOF
	fi
	(cd "$work" && gnuplot plot.gnuplot) || exit 1
	# Style the SVG links, tooltips, legend, and controls.
	awk -v ink="$ink" -v surface="$surface" -v muted="$muted" -v brand="$brand" \
		-v title="$title" -v description="$description" -v method="$method" '
		# Older gnuplot scripts embed a CDATA terminator in a JavaScript string.
		{ gsub(/"]]>"/, "\"]]]]><![CDATA[>\"") }
		/<text>/ && (index($0, title) || index($0, description)) {
			print "<title>" method "</title>"
			sub(/<text>/, "<text cursor=\"help\">")
		}
		/<text.*samples\/00-empty/ {
			sub(/samples\/00-empty/, "<a xlink:href=\"https://github.com/crownengine/crown/tree/master/samples/00-empty\" target=\"_blank\">samples/00-empty</a>")
		}
		/<text.*Full Crown package/ {
			sub(/Full Crown package/, "<a xlink:href=\"https://crownengine.org/download\" target=\"_blank\">Full Crown package</a>")
		}
		# Reference the plot for the blurred legend backdrop.
		/<\/defs>/ {
			print
			print "<g id=\"plot-data\">"
			next
		}
		/<g stroke=.none. shape-rendering=.crispEdges.>/ { print "</g>" }
		# The key background is the only filled polygon in these line plots.
		/<polygon / {
			print "<defs><clipPath id=\"legend-clip\">"
			print
			print "</clipPath>"
			print "<filter id=\"legend-blur\" color-interpolation-filters=\"sRGB\">"
			print "<feGaussianBlur stdDeviation=\"6\"/>"
			print "</filter></defs>"
			print "<g class=\"legend-background\" clip-path=\"url(#legend-clip)\" pointer-events=\"none\">"
			print
			print "<use xlink:href=\"#plot-data\" filter=\"url(#legend-blur)\"/>"
			sub(/<polygon /, "<polygon fill-opacity=\"0.55\" ")
			print
			print "</g>"
			next
		}
		/<\/svg>/ {
			print "<style>"
			printf "a { fill: %s; text-decoration: underline; }\n", brand
			print "#coord_text { display: none; }"
			print "#hypertext, #hypertextbox { transform: translateY(-32px); }"
			printf "#hypertext { fill: %s; font-family: sans-serif; font-size: 18px; }\n", ink
			printf "#hypertextbox { fill: %s; stroke: %s; }\n", surface, muted
			print "</style>"
			print "<script type=\"text/javascript\"><![CDATA["
			# Group native tooltip layers before gnuplot initializes its mouse handlers.
			print "var tooltipPlots = Array.from(document.querySelectorAll(\"#plot-data > g\")).filter(function (plot) { return plot.querySelector(\"g[onmousemove]\"); });"
			print "var keys = Array.from(new Set(Array.from(document.querySelectorAll(\"g[id$=_keyentry]\"), function (key) { return key.id; })));"
			print "keys.forEach(function (key, i) {"
			print "    document.getElementById(key.replace(\"_keyentry\", \"\")).appendChild(tooltipPlots[i]);"
			print "});"
			print "window.addEventListener(\"wheel\", function (event) {"
			print "    event.stopImmediatePropagation();"
			print "}, { capture: true, passive: true });"
			print "window.addEventListener(\"mousedown\", function (event) {"
			print "    event.stopImmediatePropagation();"
			print "}, true);"
			print "window.addEventListener(\"keydown\", function (event) {"
			print "    if ([\"+\", \"-\", \"Add\", \"Subtract\"].indexOf(event.key) !== -1)"
			print "        event.stopImmediatePropagation();"
			print "}, true);"
			print "]]></script>"
		}
		{ print }
	' "$work/$name.svg" >"$work/plots/$name.svg" || exit 1
	cat >>"$work/index.html" <<-EOF
	<figure id="$fragment">
	<object data="plots/$name.svg" type="image/svg+xml" aria-label="$title" aria-description="$method"><a href="plots/$name.svg">$title</a></object>
	<figcaption>
	<a href="#$fragment" title="Copy link to graph" aria-live="polite">Link to Graph</a> · <a href="plots/$name.svg">Open SVG</a> · <a href="plots/$name.tsv" download>Download TSV</a>
	</figcaption>
	</figure>
	EOF
	mv "$table" "$work/plots/" || exit 1
done
cat >>"$work/index.html" <<-EOF
<footer>
<a href="$repository">Measurement repository</a> · <a href="$repository/tree/master/$data_path">Source CSVs</a> ·
<a href="$repository/blob/master/run-stats.sh">Measurement script</a> · <a href="$repository/blob/master/plot.sh">Plotting script</a>
</footer>
<script>
document.querySelectorAll('figcaption a[href^="#"]').forEach(link => {
  const label = link.textContent;
  let timer;
  link.addEventListener('click', async event => {
    if (!navigator.clipboard || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey)
      return;
    event.preventDefault();
    try {
      await navigator.clipboard.writeText('$page_url' + link.hash);
    } catch {
      location.hash = link.hash;
      return;
    }
    link.textContent = 'Link copied';
    clearTimeout(timer);
    timer = setTimeout(() => link.textContent = label, 1500);
  });
});
</script>
</html>
EOF
rm -f "$output/plots/runtime-debug.svg" "$output/plots/runtime-development.svg" || exit 1
cp -R "$work/plots/." "$output/plots/" || exit 1
cat "$work/head.html" "$work/index.html" >"$output/index.html" || exit 1
: >"$output/.nojekyll"
echo "Generated $output/index.html"
if test "$unstable" -eq 0
then
	"$root/plot.sh" --unstable "$output/unstable" || exit 1
fi
