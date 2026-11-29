-- Follow symlinks on the server: hosts such as apio expose absolute links
-- (e.g. ~/personal -> /mnt/sda/personal/konstantin) that sshfs cannot resolve
-- on the client. The options are the plugin defaults plus follow_symlinks.
require("sshfs"):setup({
  sshfs_options = {
    "reconnect",
    "ConnectTimeout=5",
    "compression=yes",
    "ServerAliveInterval=15",
    "ServerAliveCountMax=3",
    "follow_symlinks",
  },
})
