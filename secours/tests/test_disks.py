from recupfacile.disks import Disk, Partition, diagnose, human_size, parse_inventory

SAMPLE = {
    "Disks": [
        {"Number": 0, "FriendlyName": "Samsung SSD 870", "Size": 500107862016,
         "PartitionStyle": "GPT", "HealthStatus": "Healthy", "IsSystem": True,
         "LogicalSectorSize": 512, "BusType": "SATA"},
        {"Number": 1, "FriendlyName": "WD Elements", "Size": 1000204886016,
         "PartitionStyle": "MBR", "HealthStatus": "Warning", "IsSystem": False,
         "LogicalSectorSize": 512, "BusType": "USB"},
    ],
    "Partitions": [
        {"DiskNumber": 0, "PartitionNumber": 3, "DriveLetter": "C", "Size": 499000000000,
         "FileSystem": "NTFS"},
        {"DiskNumber": 1, "PartitionNumber": 1, "DriveLetter": "E", "Size": 1000000000000,
         "FileSystem": "RAW"},
    ],
    "Physical": {"DeviceId": "1", "MediaType": "HDD", "ReadErrors": 12, "Temperature": 45},
}


def test_parse_and_diagnose():
    disks = parse_inventory(SAMPLE)
    assert [d.number for d in disks] == [0, 1]
    ext = disks[1]
    assert ext.letters == ["E"] and ext.read_errors == 12
    assert ext.device_path == r"\\.\PhysicalDrive1"
    diag = diagnose(ext)
    assert diag.level == "danger" and diag.image_first and diag.suggested == "failing"
    assert any("RAW" in d for d in diag.details)

    sysdisk = diagnose(disks[0])
    assert sysdisk.level == "ok"
    assert any("Windows est installé" in d for d in sysdisk.details)


def test_raw_partition_suggests_partition_scenario():
    d = Disk(2, "Clé USB", 32 * 2**30, partitions=[Partition(1, 32 * 2**30, "F", "RAW")])
    diag = diagnose(d)
    assert diag.suggested == "partition" and diag.level == "attention"


def test_human_size():
    assert human_size(1536) == "1,5 Ko"
    assert human_size(500107862016) == "465,8 Go"
