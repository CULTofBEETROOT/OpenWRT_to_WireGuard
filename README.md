# OpenWRT_to_WireGuard
This is a household's wireguard VPN client on OPENwrt OS installed on eg. r6220 NETGEAR (or others) to a remote WireGuard server VPS (see. monVPNperso repository)

REQUISITs : 
+ own a OpwnWRT-able router, eg. R6220 NETGEAR 1200
+ have a PC, ssh-key set, 
+ ethernet cableS
+ internet connection
+ WireGuard client.conf (see github CULTofBEETROOT monVPSperso)
+ remote WireGuard server (VPS / Self-Hosted) ultimately running for the full experience
-----------------
[this disappointing list of actions is transitory and will be detailed technically for simple processing shortly]
-----------------
> Create your ssh-key pair on your PC
> Reset-button your rooter
> Download the OpenWRT match : stock image, openwrt-image, update image
> Install OpenWRT from their page about your Router
> Log into OpenWRT, create your password, install your ssh-key (NETWORKS -> SSH)
> ssh into the OpenWRT os from yoru PC, plug the router to the internet or for precautions alternatively install openwrt packages (see script code) from your PC.
------------------
> create a directory /root/scripts
> copy the file from this repo into the subdirectory
> copy your WireGuard client.conf into the subdirectory 
> run the script : sh /root/scripts/router_turns_2_VPN_4_household.sh
------------------
> recommend : reboot the router and plug to internet.
> create (a router) wifi SSID connection 
> connect your wifi device to the router : !!!you should be now web ip-ed from the VPS WireGuard Server location!!!.
