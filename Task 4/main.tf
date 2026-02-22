terraform {
  required_version = ">= 1.5.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.120.0"
    }
  }
}

provider "yandex" {
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = var.zone

  # Choose ONE auth method and set values in terraform.tfvars
  token = var.yc_token
  # service_account_key_file = var.sa_key_file
}

# ---------------------------
# Networking (Terraform-managed)
# ---------------------------
resource "yandex_vpc_network" "vpc" {
  name        = var.network_name
  description = "Future 2.0 VPC (Task 4)"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = var.subnet_name
  zone           = var.zone
  network_id     = yandex_vpc_network.vpc.id
  v4_cidr_blocks = [var.subnet_cidr]
}

resource "yandex_vpc_security_group" "sg" {
  name        = "${var.project}-sg"
  description = "Allow SSH/HTTP/HTTPS inbound; all egress"
  network_id  = yandex_vpc_network.vpc.id

  ingress {
    protocol       = "TCP"
    description    = "SSH"
    v4_cidr_blocks = var.allowed_ssh_cidrs
    port           = 22
  }

  ingress {
    protocol       = "TCP"
    description    = "HTTP"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 80
  }

  ingress {
    protocol       = "TCP"
    description    = "HTTPS"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 443
  }

  egress {
    protocol       = "ANY"
    description    = "All outbound"
    v4_cidr_blocks = ["0.0.0.0/0"]
    from_port      = 0
    to_port        = 65535
  }
}

# Optional: reserve a static public IP (Terraform-managed)
resource "yandex_vpc_address" "public_ip" {
  name = "${var.project}-public-ip"

  external_ipv4_address {
    zone_id = var.zone
  }
}

# ---------------------------
# Compute (Terraform-managed)
# ---------------------------
data "yandex_compute_image" "os" {
  family = var.image_family
}

resource "yandex_compute_disk" "data_disk" {
  name = "${var.project}-data-disk"
  type = var.data_disk_type
  zone = var.zone
  size = var.data_disk_size_gb
}

resource "yandex_compute_instance" "vm" {
  name        = "${var.project}-vm"
  platform_id = var.platform_id

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory_gb
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.os.id
      size     = var.boot_disk_size_gb
      type     = var.boot_disk_type
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.data_disk.id
    auto_delete = var.data_disk_auto_delete
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = var.enable_nat
    ip_address         = var.private_ip == "" ? null : var.private_ip
    nat_ip_address     = var.enable_nat ? yandex_vpc_address.public_ip.external_ipv4_address[0].address : null
    security_group_ids = [yandex_vpc_security_group.sg.id]
  }

  metadata = {
    ssh-keys = "${var.ssh_user}:${file(var.ssh_public_key_path)}"
  }

  scheduling_policy {
    preemptible = var.preemptible
  }

  labels = {
    project = var.project
    env     = var.env
  }
}
