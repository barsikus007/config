{
  services.alloy.enable = true;
  environment.etc."alloy/00-base.alloy".text = /* alloy */ ''
    //? built-in unix exporter with systemd unit monitoring
    prometheus.exporter.unix "node" {
      enable_collectors = ["systemd"]
    }

    //? Grafana -> Dashboards -> New -> Import -> 1860
    prometheus.scrape "node" {
      targets         = prometheus.exporter.unix.node.targets
      forward_to      = [prometheus.remote_write.nas.receiver]
      scrape_interval = "30s"
      job_name        = "node"
    }
  '';
}
