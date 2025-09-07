# Роли сервисного аккаунта
# iam.serviceAccounts.accessKeyAdmin - чтобы создавать S3-ключи
# storage.admin — чтобы создавать бакеты в облачном хранилище
# vpc.privateAdmin - чтобы создавать VPC
# vpc.publicAdmin - чтобы создавать публичные IP
# vpc.securityGroups.admin - чтобы создавать security groups
# compute.admin — чтобы создавать VM

locals {
  # Достаём id сервисного аккаунта из JSON-ключа, который уже используете в providers.tf
  sa_id = jsondecode(file(var.sa_key_file)).service_account_id
}


data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-24-04-lts"
}

# VPC
resource "yandex_vpc_network" "net" {
  name = "bench-net"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = "bench-subnet-a"
  zone           = var.zone
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = ["10.10.10.0/24"]
}

# SG: SSH + NFS/S3FS не требует открытия портов на ВМ (работает поверх HTTPS), но оставим базовый egress any
resource "yandex_vpc_security_group" "sg" {
  name        = "bench-sg"
  network_id  = yandex_vpc_network.net.id
  description = "Allow SSH in, any out"

  ingress {
    protocol       = "TCP"
    description    = "SSH"
    port           = 22
    v4_cidr_blocks = [var.my_ip]
  }

  egress {
    protocol       = "ANY"
    description    = "Any egress"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# Создаём статический S3-ключ для этого сервисного аккаунта
resource "yandex_iam_service_account_static_access_key" "sa_s3" {
  service_account_id = local.sa_id
  description        = "Static S3 key for TF HW05-2"
}

#resource "yandex_resourcemanager_folder_iam_member" "sa_storage_admin" {
#  folder_id = var.folder_id
#  role      = "storage.admin"
#  member    = "serviceAccount:${local.sa_id}"
#}



# Бакет S3
resource "yandex_storage_bucket" "bucket" {
  bucket        = var.bucket_name
  access_key    = yandex_iam_service_account_static_access_key.sa_s3.access_key
  secret_key    = yandex_iam_service_account_static_access_key.sa_s3.secret_key
  folder_id     = var.folder_id
  force_destroy = true
  # Версионирование/публичность/политики — по желанию
}

# Доп. диски
resource "yandex_compute_disk" "ssd" {
  name = "${var.instance_name}-ssd"
  type = "network-ssd"
  size = var.ssd_size_gb
  zone = var.zone
}

resource "yandex_compute_disk" "hdd" {
  name = "${var.instance_name}-hdd"
  type = "network-hdd"
  size = var.hdd_size_gb
  zone = var.zone
}

# ВМ
data "local_file" "ssh_pub" {
  filename = var.ssh_public_key_path
}

# cloud-init (user-data)
locals {
  cloud_init = <<-CLOUD
  #cloud-config
  package_update: true
  packages:
    - fio
    - nfs-common
    - unzip
    - build-essential
    - automake
    - libfuse-dev
    - libcurl4-openssl-dev
    - libxml2-dev
    - pkg-config
    - libssl-dev
    - git
    - fuse
    - fuse3
    - ca-certificates

  write_files:
    - path: /usr/local/bin/disk-bench.sh
      permissions: '0755'
      owner: root:root
      content: |
        #!/usr/bin/env bash
        set -euo pipefail

        OUT="/var/log/disk-bench.txt"
        : > "$OUT"

        function bench() {
          MNT="$1"
          LABEL="$2"
          echo "=== Benchmark: $LABEL ($MNT) - $(date) ===" | tee -a "$OUT"

          # 1) Seq write (1M blocks)
          fio --name=seqwrite --rw=write --bs=1M --size=2G --ioengine=libaio --direct=1 --numjobs=1 \
              --filename="$MNT/fio_testfile" --group_reporting --eta-newline=5 | tee -a "$OUT"

          sync; sleep 5

          # 2) Seq read (1M blocks)
          fio --name=seqread --rw=read --bs=1M --size=2G --ioengine=libaio --direct=1 --numjobs=1 \
              --filename="$MNT/fio_testfile" --group_reporting --eta-newline=5 | tee -a "$OUT"

          # 3) Rand write 4k
          fio --name=randwrite4k --rw=randwrite --bs=4k --size=2G --ioengine=libaio --direct=1 --numjobs=4 \
              --filename="$MNT/fio_randfile" --group_reporting --runtime=60 --time_based | tee -a "$OUT"

          # 4) Rand read 4k
          fio --name=randread4k --rw=randread --bs=4k --size=2G --ioengine=libaio --direct=1 --numjobs=4 \
              --filename="$MNT/fio_randfile" --group_reporting --runtime=60 --time_based | tee -a "$OUT"

          rm -f "$MNT/fio_testfile" "$MNT/fio_randfile"
          echo -e "=== Done: $LABEL ===\n" | tee -a "$OUT"
        }

        bench /mnt/ssd "SSD"
        bench /mnt/hdd "HDD"
        bench /mnt/s3  "S3 (s3fs)"

        echo "All benchmarks finished. See $OUT"

    - path: /root/s3fs-credentials
      permissions: '0600'
      owner: root:root
      content: "${yandex_iam_service_account_static_access_key.sa_s3.access_key}:${yandex_iam_service_account_static_access_key.sa_s3.secret_key}"

  runcmd:
    # Подписи и файловые системы на дисках
    - [ bash, -lc, "mkfs.ext4 -L SSDDATA /dev/vdb" ]
    - [ bash, -lc, "mkfs.ext4 -L HDDDATA /dev/vdc" ]
    - [ bash, -lc, "mkdir -p /mnt/ssd /mnt/hdd /mnt/s3" ]

    # FSTAB по LABEL (чтобы переживало рестарты и смены имен /dev/vdX)
    - [ bash, -lc, "echo 'LABEL=SSDDATA /mnt/ssd ext4 defaults,nofail 0 2' >> /etc/fstab" ]
    - [ bash, -lc, "echo 'LABEL=HDDDATA /mnt/hdd ext4 defaults,nofail 0 2' >> /etc/fstab" ]
    - [ bash, -lc, "mount -a" ]

    # Установка s3fs
    - [ bash, -lc, "apt-get install -y s3fs" ]
    - [ bash, -lc, "install -m 600 /root/s3fs-credentials /etc/passwd-s3fs" ]

    # Монтируем бакет как /mnt/s3
    - [ bash, -lc, "echo '${yandex_storage_bucket.bucket.bucket} /mnt/s3 fuse.s3fs _netdev,allow_other,use_path_request_style,url=https://storage.yandexcloud.net,umask=0022,uid=1000,gid=1000 0 0' >> /etc/fstab" ]
    - [ bash, -lc, "mount /mnt/s3 || (sleep 5 && mount /mnt/s3)" ]

    # Финал
    - [ bash, -lc, "echo 'Ready: disks mounted, s3 mounted, fio installed. Run: sudo /usr/local/bin/disk-bench.sh'" ]
  CLOUD
}


resource "yandex_compute_instance" "vm" {
  name        = var.instance_name
  platform_id = "standard-v3"
  zone        = var.zone

  resources {
    cores  = var.vm_cores
    memory = var.vm_memory_gb
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = 20
      type     = "network-ssd"
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.ssd.id
    device_name = "vdb"
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.hdd.id
    device_name = "vdc"
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.sg.id]
  }

  metadata = {
    ssh-keys  = "ubuntu:${chomp(data.local_file.ssh_pub.content)}"
    user-data = local.cloud_init
  }
}
