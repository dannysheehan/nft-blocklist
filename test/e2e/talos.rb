# All infrastructure values come from the controller's environment.
module TalosGuest
  def self.configure(config)
    config.vm.communicator = :talos
    config.vm.provider :talos do |t|
      t.hostname = ENV.fetch("TALOS_HOSTNAME")
      t.name = "nft-e2e-#{ENV.fetch('TALOS_TEST_ID')}"
      raise "Invalid TALOS_TEST_ID" unless t.name.match?(/\Anft-e2e-[a-z0-9-]{1,32}\z/)
      t.cpu = 1
      t.memory_mib = Integer(ENV.fetch("TALOS_MEMORY_MIB", "1024"), 10)
      t.disk_gib = Integer(ENV.fetch("TALOS_DISK_GIB"), 10)
      t.cpu_budget = Integer(ENV.fetch("TALOS_CPU_BUDGET"), 10)
      t.memory_budget_gib = Integer(ENV.fetch("TALOS_MEMORY_BUDGET_GIB"), 10)
      t.disk_budget_gib = Integer(ENV.fetch("TALOS_DISK_BUDGET_GIB"), 10)
      t.pool = ENV.fetch("TALOS_POOL")
      t.mount = ENV.fetch("TALOS_MOUNT")
      t.library = ENV.fetch("TALOS_LIBRARY")
      t.image = ENV.fetch("TALOS_IMAGE")
      t.digest = ENV.fetch("IMAGE_DIGEST")
      t.link = ENV.fetch("TALOS_LINK")
      t.ssh_user = "nfttest"
      t.ssh_key = File.expand_path(ENV.fetch("GUEST_KEY"))
      t.ssh_cidr = ENV.fetch("TALOS_SSH_CIDR")
      public_key = File.read("#{t.ssh_key}.pub").strip
      raise "Set GUEST_KEY to an Ed25519 key pair" unless public_key.match?(/\Assh-ed25519 [A-Za-z0-9+\/=]+(?: .*)?\z/)
      public_key = public_key.split.take(2).join(" ")
      t.user_data = <<~CLOUD
        #cloud-config
        preserve_hostname: true
        disable_root: true
        ssh_pwauth: false
        users:
          - name: nfttest
            lock_passwd: true
            shell: /bin/bash
            sudo: "ALL=(ALL) NOPASSWD:ALL"
            ssh_authorized_keys:
              - #{public_key}
        ssh_genkeytypes: [ed25519]
        write_files:
          - path: /var/lib/cloud/scripts/per-boot/talos-ssh
            permissions: '0755'
            content: |
              #!/bin/sh
              set -eu
              id=$(cat /var/lib/cloud/data/instance-id)
              addr=$(ip -4 -o addr show scope global | awk 'NR==1 {split($4,a,"/");print a[1]}')
              key=$(awk '{print $2}' /etc/ssh/ssh_host_ed25519_key.pub)
              echo "VT-SSH $id $addr $key" >/dev/ttyS0
      CLOUD
      if ENV.fetch("TALOS_TEST_BOX") == "debian14"
        # Forky daily can leave the single virtio NIC unmanaged on first boot.
        t.user_data += <<~FORKY
          bootcmd:
            - |
              set -eu
              if ! ip -4 -o addr show scope global | grep -q .; then
                cat > /etc/systemd/network/05-nft-test.network <<'NETWORK'
              [Match]
              Driver=virtio_net
              [Network]
              DHCP=ipv4
              NETWORK
                networkctl reload
                timeout 45 sh -c 'until ip -4 -o addr show scope global | grep -q .; do sleep 1; done'
              fi
        FORKY
      end
    end
  end
end
