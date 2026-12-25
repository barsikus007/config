{
  zramSwap = {
    enable = true;
    #? zeros eat swap slots 1:1 while costing no RAM (was 1GB of RAM usage per 20GB of swap)
    memoryPercent = 300;
  };
  #? aka mem_limit
  services.zram-generator.settings.zram0.zram-resident-limit = "ram / 2";
}
