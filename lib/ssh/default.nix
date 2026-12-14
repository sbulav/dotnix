_: {
  sshKeys = {
    personal = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDKkF+Sos0pJAYSJaEfjlRHWZJjguTUAvx31wl/djzpsF4xO6V1Mz8DpX5PL+wK50UGePl6a0WiIRccKhX6dVDoY3qeCk5pW6h6qKubrew/hekWpqJSyu8PrdKCZoBieACSS3T5CLT6APJbKA5d8dd4vwfkPhF8HhctxrlzrAOetuTLSXz+Aw3gR3s6fAMUKa3qoPSM9+sdtD7bIj4yfF2+8JS4LOXEnrjZMJdhyvFdC8uoxO8dTCrKGDBw4d6k3F4ZiaL7u/jaelIUa9Pk3OtQMyf+Ein0HUNZ3jzOsRvLtCMp0mJG+bRgENWWVyb1RrUSSlEb3k1d8DJMupr6VuGz sab@yubikey"
      # The default Ed25519 identity on mz retains its original comment.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGAqWpwRz9bkExi6AkwNfbguCX/8ujTBaENVjdg6BALT sab@mbp16"
    ];
    globaldots = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH4DJNGHxnGtkLrE7Pb2mKyy8mD3u3KrmHxt0i+hhVfs sab@globaldots";
    # Still used by mz to administer both servers.
    fedoraz = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDH2vxB14+ZGFFgtQ6UQ6zw33r/4e/vkMIzNKeaTnDRHmmfnjDSU5oXWt7OSCZQw8zPSbzPV7QPKC9MwEdsl9ZXr4kVxAvN/d/oI/cBU/77tMDW/m1d+SEqhztNrBfpSIavuCT+K9l1vMr/R4qoRxSfLRVsBhr3Xfk3bxZ2vh9dsefZXbL4/ebzW74RUoh1GccPqvBQJxP/+wYsyspn3lsmEi2AbIJprR6fN2Vb3pTW/D0E7k2iIcuBOd1hsw3mn5e2OpXOG2R0XcssBjlquS23up3sIujbw46gITIe1+kCLnmCfGXRDOmcUfB4ySwUlFma8RjcZg7vTGUe47PNJmo3 sab@fedoraz.sbulav.tk";
    # Herdr from zanoza to mz, and the sab-run Restic jobs to beez.
    zanoza = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPhz1eq3urXjH/zUC4xdcwurGlpVml0fcisxJwx25aRE sab@zanoza";
  };
}
