# Домашнее задание: GFS2 хранилище 
* Примечание: из-за недостатка ресурсов, VirtualBox пришлось заменить на YandexCloud

## Цель работы
* развернуть конфигурацию для общего хранилища с GFS2, используя Terraform для автоматического создания виртуальных машин;
* настроить базовую конфигурацию GFS2 для совместного использования диска между виртуальными машинами.

## 1. Подготовка окружения
1. В **Yandex Cloud** создано облако с каталогом `Default` и сервисный аккаунт `terraform` с правами доступа.
   ![Облако](Screenshots/image.png)

2. Настроено подключение к облаку через консоль и утилиту `yc` CLI:
   
   PS A:\OTUS\Terraform\terraform> yc config list
   subject-id: ajep6lgs4m5fim******
   username: user@yandex.ru
   cloud-id: b1gknc5js41jvi******
   folder-id: b1gjcfqd68s2e6******
   compute-default-zone: ru-central1-a
   
3. На локальный ПК скачан и установлен пакет **Terraform v1.16.5**:
   ![Проверка версии](Screenshots/image-01.png)

4. Настроено зеркало провайдеров Yandex Cloud в файле `%APPDATA%\terraform.rc` в каталоге пользователя:
   
   provider_installation {
     network_mirror {
       url     = "https://yandexcloud.net"
       include = ["registry.terraform.io/*/*"]
     }
     direct {
       exclude = ["registry.terraform.io/*/*"]
     }
   }
   
## 2. Создание инфраструктуры с Terraform:
1. Добавление провайдера и настроек сервисного аккаунта в `main.tf`:
   ![Конфигурация](Screenshots/image-1.png)
2. Для сервисного аккаунта создан авторизованный ключ (`terraform_key.json`), а для доступа к ВМ сгенерирована пара SSH-ключей (`terraform_key` и `terraform_key.pub`).
3. Для безопасности и универсальности конфигурации создан файл **`variables.tf`**, в котором объявлены переменные для идентификации в облаке (с атрибутом `sensitive = true`), а также переменные для параметров будущей виртуальной машины.
4. Создан файл **`yc-terraform.auto.tfvars`** для хранения реальных значений переменных.
5. Создан файл **`.gitignore`**, чтобы исключить загрузку конфиденциальных данных, плагинов и файлов состояния в Git:
   
   .terraform/
   *.tfstate
   *.tfstate.*
   .terraform.lock.hcl
   *.tfvars
   terraform-sa/
6. Создание манифестов для развертывания виртуальных машин
Для ВМ с дополнительным iSCSI-диском в main.tf добавлен манифест:

Дополнительный диск iSCSI

resource "yandex_compute_disk" "iscsi_shared_disk" {
  name = "iscsi-shared-disk"
  type = var.vm_disk_type
  zone = var.yc_zone
  size = var.vm_disk_size
}

Одна виртуальная машина с дополнительным iSCSI

resource "yandex_compute_instance" "iscsi_target" {
  name        = "iscsi-target"
  hostname    = "iscsi-target"
  platform_id = var.vm_platform_id
  zone        = var.yc_zone

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.os_image.id
      size     = var.vm_disk_size
      type     = var.vm_disk_type
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.iscsi_shared_disk.id
    device_name = "iscsi-data"
  }

  network_interface {
    subnet_id  = yandex_vpc_subnet.gfs2_subnet.id
    ip_address = "192.168.10.10"
    nat        = true
  }

  metadata = {
    ssh-keys = "${var.vm_user}:${trimspace(file(var.ssh_public_key_path))}"
  }
} 

Для создания 3-х ВМ которые будут выступать как распределенное зранилище GFS2 добавлен следующий код:

Дополнительные диски для каждой из 3 виртуальных машин кластера GFS2

resource "yandex_compute_disk" "gfs2_node_disks" {
  count = var.gfs2_nodes_count
  name  = "gfs2-node-${count.index + 1}-extra-disk"
  type  = var.vm_disk_type
  zone  = var.yc_zone
  size  = var.vm_disk_size
}

Три виртуальные машины для кластера GFS2
resource "yandex_compute_instance" "gfs2_nodes" {
  count       = var.gfs2_nodes_count
  name        = "gfs2-node-${count.index + 1}"
  hostname    = "gfs2-node-${count.index + 1}"
  platform_id = var.vm_platform_id
  zone        = var.yc_zone

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.os_image.id
      size     = var.vm_disk_size
      type     = var.vm_disk_type
    }
  }

  secondary_disk {
    disk_id     = yandex_compute_disk.gfs2_node_disks[count.index].id
    device_name = "node-extra-data"
  }

  network_interface {
    subnet_id  = yandex_vpc_subnet.gfs2_subnet.id
    ip_address = "192.168.10.1${count.index + 1}" # разные для количества указанного в var.gfs2_nodes_count (3)
    nat        = true
  }

  metadata = {
    ssh-keys = "${var.vm_user}:${trimspace(file(var.ssh_public_key_path))}"
  }
}

7. Вывод IP адресов виртуальных машин реализован в файле outputs.tf

Для Таргета
output "iscsi_target_ips" {
  description = "Внешний и внутренний IP-адреса iSCSI-сервера"
  value = {
    external = yandex_compute_instance.iscsi_target.network_interface.0.nat_ip_address
    internal = yandex_compute_instance.iscsi_target.network_interface.0.ip_address
  }
}

Для кластера gfs2
output "gfs2_nodes_ips" {
  description = "Внешние и внутренние IP-адреса узлов кластера GFS2"
  value = {
    for node in yandex_compute_instance.gfs2_nodes :
    node.name => {
      external = node.network_interface.0.nat_ip_address
      internal = node.network_interface.0.ip_address
    }
  }
}

8. Проверка конфигурации teraform и пробное развертывание
![Успешная инициализация](Screenshots/image-10.png)
![terraform plan показывает будущие IP](Screenshots/image-11.png)

## 3. Создание Ansible роли для GFS2:
1. Для автоматического создания файла inventory.ini в main.tf добавлены модули работы с ansimble:
...
    local = {
      source  = "hashicorp/local"
      version = ">= 2.4.0"
    }
...
resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../ansible/inventory.ini"
  content  = <<-EOT
    [iscsi]
    iscsi-target ansible_host=${yandex_compute_instance.iscsi_target.network_interface.0.nat_ip_address} internal_ip=${yandex_compute_instance.iscsi_target.network_interface.0.ip_address}

    [gfs2_nodes]
    %{for idx, node in yandex_compute_instance.gfs2_nodes~}
    ${node.name} ansible_host=${node.network_interface.0.nat_ip_address} internal_ip=${node.network_interface.0.ip_address} node_id=${idx + 1}
    %{endfor~}

    [all:vars]
    ansible_user=${var.vm_user}
    ansible_ssh_private_key_file=${var.ssh_private_key_path}
    ansible_ssh_common_args='-o StrictHostKeyChecking=no'
  EOT
}
2. В Файл ansible.cfg добавляем правила работы Ansible внутри директории ansible/

[defaults]
inventory = inventory.ini
host_key_checking = False
retry_files_enabled = False
interpreter_python = auto_silent

3. В файле all.yml заданы общие переменные для всех создаваемых ВМ.

iscsi_target_ip: "192.168.10.10"
iscsi_iqn: "otus:gfs2.target1"
iscsi_device: "/dev/disk/by-id/virtio-iscsi-data"

cluster_name: "gfs2_cluster"
hacluster_password: "OtusPassword123!"

vg_name: "vg_gfs2"
lv_name: "lv_gfs2"
mount_point: "/mnt/gfs2"

4. Создание роли для ВМ c iSCSI в файле ansible/roles/iscsi_target/tasks/main.yml, которая выполняет установку пакета tgt для обеспечения доступа к диску по iSCSI

- name: Установка пакета targetcli-fb для настройки iSCSI Target (LIO)
  apt:
    name: targetcli-fb
    state: present
    update_cache: yes

- name: Включение и запуск службы rtslib-fb-targetctl
  service:
    name: rtslib-fb-targetctl
    state: started
    enabled: yes

- name: Настройка iSCSI Target, backstore и прав доступа через targetcli
  shell: |
    targetcli /backstores/block create name=gfs2_disk dev={{ iscsi_device }}
    targetcli /iscsi create {{ iscsi_iqn }}
    targetcli /iscsi/{{ iscsi_iqn }}/tpg1/luns create /backstores/block/gfs2_disk
    targetcli /iscsi/{{ iscsi_iqn }}/tpg1/set attribute authentication=0 generate_node_acls=1 demo_mode_write_protect=0
    targetcli saveconfig
  args:n
    creates: /etc/rtslib-fb-target/saveconfig.json

5. Настройка роли для ВМ входящих в кластер GFS2в файле ansible/roles/gfs2_cluster/tasks/main.yml:
Установка необходимых пакетов:
- name: Установка пакетов iSCSI, LVM2 и GFS2
  apt:
    name:
      - open-iscsi
      - lvm2
      - gfs2-utils
    state: present
    update_cache: yes

- name: Включение и запуск iSCSI инициатора
  service:
    name: open-iscsi
    state: started
    enabled: yes

- name: Обнаружение iSCSI таргета
  command: iscsiadm -m discovery -t st -p {{ iscsi_target_ip }}
  changed_when: false

- name: Подключение к iSCSI таргету (login)
  command: iscsiadm -m node -T {{ iscsi_iqn }} -p {{ iscsi_target_ip }} --login
  register: iscsi_login
  failed_when: iscsi_login.rc != 0 and 'already exists' not in iscsi_login.stderr
  changed_when: iscsi_login.rc == 0

- name: Настройка автоматического подключения iSCSI при загрузке
  command: iscsiadm -m node -T {{ iscsi_iqn }} -p {{ iscsi_target_ip }} --op update -n node.startup -v automatic

- name: Ожидание появления блочного устройства /dev/sda (5 сек)
  pause:
    seconds: 5

- name: Загрузка модуля ядра gfs2
  modprobe:
    name: gfs2
    state: present


Создание тома LVM на выделенном диске от iSCSI.
- name: Создание томов LVM на общем iSCSI-диске (с 1-го узла)
  shell: |
    pvcreate -y /dev/sda
    vgcreate {{ vg_name }} /dev/sda
    lvcreate -y -L 9G -n {{ lv_name }} {{ vg_name }}
  when: inventory_hostname == 'gfs2-node-1'
  run_once: true

- name: Обновление списка томов LVM на остальных узлах
  command: vgchange -ay {{ vg_name }}
  when: inventory_hostname != 'gfs2-node-1'


Инициализация и монтирование GFS2
- name: Форматирование тома в файловую систему GFS2 (3 журнала)
  command: mkfs.gfs2 -O -p lock_nolock -j 3 /dev/{{ vg_name }}/{{ lv_name }}
  when: inventory_hostname == 'gfs2-node-1'
  run_once: true

- name: Создание точки монтирования {{ mount_point }}
  file:
    path: "{{ mount_point }}"
    state: directory
    mode: '0777'

- name: Монтирование GFS2 на всех 3 узлах
  mount:
    path: "{{ mount_point }}"
    src: "/dev/{{ vg_name }}/{{ lv_name }}"
    fstype: gfs2
    opts: "_netdev,noatime"
    state: mounted


## 4. Запуск и тестироваие.
1. Развертывание ВМ при помощи terraform apply
При первой попытке уперся в доступный лимит HDD в YC, после обращения в техподдержку, лимит был увеличен и 4 ВМ создались.
![Успешное создание ВМ и их IP](Screenshots/image-13.png)
2. также был создан файл inventary.ini со следующим наполнением:

[iscsi]
iscsi-target ansible_host=89.169.148.50 internal_ip=192.168.10.10

[gfs2_nodes]
    gfs2-node-1 ansible_host=84.252.128.102 internal_ip=192.168.10.11 node_id=1
    gfs2-node-2 ansible_host=46.21.244.151 internal_ip=192.168.10.12 node_id=2
    gfs2-node-3 ansible_host=89.169.142.98 internal_ip=192.168.10.13 node_id=3

[all:vars]
ansible_user=ubuntu
ansible_ssh_private_key_file=../terraform/terraform-sa/terraform_key
ansible_ssh_common_args='-o StrictHostKeyChecking=no'

3. для запуска плейбуков ansible будет исполшьзоваться ВМ iscsi-target. Для этого на нее нужно скопировать каталог ansible и приватный ключ
 ![Загрузка файлов](Screenshots/image-14.png)
4. установка ansible на iscsi-target командой sudo apt update && sudo apt install -y ansible
![Процесс установки](Screenshots/image-15.png)
5. при попытке подключения появились ошибки (так как изначально планировалось запускать плейбук с локального ПК,  то и пути к ключам в файле inventory.ini остались локальными)
![Ошибка PING](Screenshots/image-16.png)
Строка 
ansible_ssh_private_key_file=../terraform/terraform-sa/terraform_key
Заменена на строку
ansible_ssh_private_key_file=~/.ssh/gfs2_key
И на сам ключ выданы необходимые права
chmod 600 ~/.ssh/gfs2_key

После этого был получен ответ от всех 4-х ВМ
![Успешное подключение](Screenshots/image-17.png)

6. Запуск основного плейбука командой ansible-playbook site.yml
В процессе работы на iscsi-target была установлена служба tgt и добавлен диск.
![Процесс](Screenshots/image-18.png)

Далее началась настройка 3-х узлов с GFS2, но она завершилась с ошибкой, так как не зватили компонентов ядра.
![Ошибки](Screenshots/image-19.png)

В роль была добавлена следующая строка в раздел установки компонентов
- linux-modules-extra-{{ ansible_kernel }}

После внесения изменений плейбук отработал без ошибок
![Успешное выполнение](Screenshots/image-20.png)

skipped на ноде gfs2-node-1 связан с тем что при первом запуске на нем уже создавался lvm том, а в задачу добавлено условие пропускать, если том уже существует
when: inventory_hostname != 'gfs2-node-1'

## 5. Проверка результата
1. проверяем наличие смонтированной директории при помощи запуска команды df через ansibe
![Успешно](Screenshots/image-21.png)
На скриншоте видно, что в каталог /mnt/gfs2 смонтировано устройство с типом файловой системы gfs2

2. Проверка подключенных устройств на первой ноде
![Список](Screenshots/image-22.png)

3. Проверка записи файла в GFS2
![чтение файла из GFS2](Screenshots/image-23.png)

4. проверка наличия файла с третьей ноды
проверка точек монтирования
![gfs2 присутствует](Screenshots/image-24.png)
Проверка наличия файла
![файл открывается](Screenshots/image-25.png)