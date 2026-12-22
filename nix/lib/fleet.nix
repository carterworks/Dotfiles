{
  tailnetDomain = "dropbear-tortoise.ts.net";
  beszelHubKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF1/IIfYiCiY3Rt53kiRdsmuJQ3ds+Vaavx8j1xeU/Ky";
  adminSshKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILR4/6L4CG8EylhmV7laHQyn81YfQTk63tKWP4y9GB2O";

  # DHCP reservations on the router; TrueNAS exports NFS only to prostagma's.
  lan = {
    truenas = "192.168.5.252";
    prostagma = "192.168.4.29";
    raspberrypi = "192.168.5.230";
  };

  nasIds = {
    apps = 568;
    humans = 3000;
    media = 3004;
  };
}
