variable "cloud_id" {
  description = "Yandex Cloud cloud ID"
  type        = string
}

variable "folder_id" {
  description = "Yandex Cloud folder ID"
  type        = string
}

variable "zone" {
  description = "Default AZ (avoid ru-central1-c)"
  type        = string
  default     = "ru-central1-a"
}

variable "sa_key_file" {
  description = "Path to service account key JSON"
  type        = string
  # Пример из твоей памяти: C:\\otus\\scripts\\new_authorized_key.json
}

variable "ssh_public_key_path" {
  description = "Path to your SSH public key"
  type        = string
  # default     = "~/.ssh/id_rsa.pub"
}

# Разрешённый источник SSH (твой внешний IP/CIDR)
variable "my_ip" {
  description = "CIDR allowed for SSH"
  type        = string
  # default     = "0.0.0.0/0"
}

variable "instance_name" {
  description = "VM name"
  type        = string
  default     = "bench-vm"
}

variable "bucket_name" {
  description = "S3 bucket for network storage"
  type        = string
}

variable "sa_name" {
  description = "Service Account name for S3 static keys"
  type        = string
  default     = "sa-s3-bench"
}

variable "image_id" {
  description = "Ubuntu image id"
  type        = string
  default     = "fd8qvc4r4q0q5u4e6c4p" # Ubuntu 20.04 LTS (пример; можно поменять на актуальный)
}

variable "vm_cores" {
  type    = number
  default = 2
}
variable "vm_memory_gb" {
  type    = number
  default = 4
}

variable "ssd_size_gb" {
  type    = number
  default = 20
}
variable "hdd_size_gb" {
  type    = number
  default = 50
}


