# Switch and rollback

Claude runs these commands later, from this repository; no switch was performed here. First require sh tools/http-site-test.sh --systemd to pass against the live origin, including its same-port restart with the journal stream socket. Each attempt uses a fresh directory, so a previous failed release can remain in place.
~~~sh
set -eu
target/velvalia build examples/site/main.vva --library-dir library --grant output --grant listener=127.0.0.1:8798 --grant clock --grant ready --grant stop -o target/velvalia-site
site_release=$(sudo mktemp -d "/opt/velvalia-site/releases/programs-$(git rev-parse --short HEAD).XXXXXX"); sudo chmod 0755 "$site_release"
sudo install -m 0755 target/velvalia-site "$site_release/velvalia-site"
sudo cp /etc/systemd/system/velvalia-site.service "$site_release/previous.service"; sudo ln -s "$(readlink -f /opt/velvalia-site/current)" "$site_release/previous"
sudo ln -sfnT "$site_release" /opt/velvalia-site/.programs-attempt
sudo ln -sfnT "$site_release" /opt/velvalia-site/.programs-next; sudo mv -Tf /opt/velvalia-site/.programs-next /opt/velvalia-site/current
sudo install -m 0644 examples/velvalia-site.service /etc/systemd/system/velvalia-site.service
sudo systemctl daemon-reload; sudo systemctl restart velvalia-site
sh tools/http-site-test.sh --systemd
~~~
Rollback the recorded attempt after activation; safe to retry from a fresh shell, including after the current pointer was restored:
~~~sh
set -eu; site_failed=$(readlink -f /opt/velvalia-site/.programs-attempt); site_previous=$(readlink -f "$site_failed/previous")
site_current=$(readlink -f /opt/velvalia-site/current); test "$site_current" = "$site_failed" || test "$site_current" = "$site_previous"
sudo cp "$site_failed/previous.service" /etc/systemd/system/velvalia-site.service
sudo ln -sfnT "$site_previous" /opt/velvalia-site/.programs-rollback
sudo mv -Tf /opt/velvalia-site/.programs-rollback /opt/velvalia-site/current
sudo systemctl daemon-reload; sudo systemctl restart velvalia-site
~~~
