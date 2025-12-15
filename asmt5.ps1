################################################################
# COMP 521 - Assignment 5
# Disk Partition Manager 
################################################################

# ------------------------------
# Helpers
# ------------------------------

function Read-NonEmptyString {
    param(
        [string]$Prompt
    )

    while ($true) {
        $rawValue = Read-Host $Prompt
        $trimmedValue = ([string]$rawValue).Trim()
        if (-not [string]::IsNullOrWhiteSpace($trimmedValue)) {
            return $trimmedValue
        }
        Write-Host "Input cannot be empty. Try again."
    }
}

function Read-PositiveNumber {
    param(
        [string]$Prompt
    )

    while ($true) {
        $rawValue = (Read-Host $Prompt).Trim()
        $parsed = 0.0
        if ([double]::TryParse($rawValue, [ref]$parsed) -and $parsed -ge 0) {
            return $parsed
        }
        Write-Host "Please enter a valid number (0 or greater)."
    }
}

function Normalize-VolumeKey {
    param(
        [string]$RawVolume
    )

    # Accept inputs like: C, c, C:, c:
    $normalized = ([string]$RawVolume).Trim().ToUpper()
    $normalized = $normalized.TrimEnd(':')

    # If they typed something like C:\, trim trailing slashes too
    $normalized = $normalized.TrimEnd('\\')

    return $normalized
}

function Compute-FreePercent {
    param(
        [double]$CapacityGb,
        [double]$FreeGb
    )

    if ($CapacityGb -le 0) { return 0.0 }
    return [math]::Round(($FreeGb / $CapacityGb) * 100.0, 2)
}

function Pack-PartitionRecord {
    param(
        [char]$TabCharacter,
        [string[]]$Fields
    )

    return ($Fields -join $TabCharacter)
}

function Unpack-PartitionRecord {
    param(
        [char]$TabCharacter,
        [string]$Packed
    )

    return ($Packed.Split($TabCharacter))
}


################################################################
# Create new partition
function create_partition {
param ($ptable)

# define tab
    $tabCharacter = [char]9

# prompt for volume (to be used as hash key)
    $rawVolumeInput = Read-Host "Enter volume (e.g., C or C:)"
    $volumeKey = Normalize-VolumeKey $rawVolumeInput
    if ([string]::IsNullOrWhiteSpace($volumeKey)) {
        Write-Host "Volume cannot be empty."
        return $ptable
    }

# check if drive partition already exists, if so, exit
    if ($ptable.ContainsKey($volumeKey)) {
        Write-Host "Partition '$volumeKey' already exists. Use resize/delete instead."
        return $ptable
    }

# prompt for other fields (partition type, file system, status, capacity, free space, fault tolerance, overhead)
    $partitionLayout = Read-NonEmptyString "Enter layout (e.g., Simple)"
    $partitionType = Read-NonEmptyString "Enter partition type (e.g., Basic)"
    $fileSystemName = Read-NonEmptyString "Enter file system (e.g., NTFS)"
    $partitionStatus = Read-NonEmptyString "Enter status (e.g., Healthy)"

    $capacityGb = Read-PositiveNumber "Enter capacity in GB (number)"
    $freeSpaceGb = Read-PositiveNumber "Enter free space in GB (number)"

    $faultToleranceLabel = Read-NonEmptyString "Enter fault tolerance (e.g., No)"
    $overheadText = Read-NonEmptyString "Enter overhead (e.g., 0%)"

    # Basic validation : free cannot exceed capacity
    if ($freeSpaceGb -gt $capacityGb) {
        Write-Host "Free space cannot exceed capacity. Adjusting free space to capacity."
        $freeSpaceGb = $capacityGb
    }

# calculate free space percent
    $freeSpacePercent = Compute-FreePercent -CapacityGb $capacityGb -FreeGb $freeSpaceGb

# concatenate field values to be used as value for hash key

    $capacityDisplay = "{0:N2} GB" -f $capacityGb
    $freeDisplay = "{0:N2} GB" -f $freeSpaceGb
    $freePercentDisplay = "{0:N2}%" -f $freeSpacePercent

    $recordFields = @(
        $partitionLayout,
        $partitionType,
        $fileSystemName,
        $partitionStatus,
        $capacityDisplay,
        $freeDisplay,
        $freePercentDisplay,
        $faultToleranceLabel,
        $overheadText
    )

# set hash key value to concatenated fields
    $packedRecord = Pack-PartitionRecord -TabCharacter $tabCharacter -Fields $recordFields
    $ptable[$volumeKey] = $packedRecord

    Write-Host "Created partition '$volumeKey'."
    return $ptable
}


# ------------------------------
# Additional functions
# ------------------------------

function resize_partition {
    param($ptable)

    $tabCharacter = [char]9

    $rawVolumeInput = Read-Host "Enter volume to resize (e.g., C or C:)"
    $volumeKey = Normalize-VolumeKey $rawVolumeInput

    if (-not $ptable.ContainsKey($volumeKey)) {
        Write-Host "Partition '$volumeKey' does not exist."
        return $ptable
    }

    $existingFields = Unpack-PartitionRecord -TabCharacter $tabCharacter -Packed $ptable[$volumeKey]

    # Field positions are based on how you packed the record in create_partition:
    # 0 Layout
    # 1 Type
    # 2 FileSystem
    # 3 Status
    # 4 CapacityDisplay
    # 5 FreeDisplay
    # 6 FreePercentDisplay
    # 7 FaultTolerance
    # 8 Overhead

    $oldCapacityGb = 0.0
    $oldFreeGb = 0.0

    $capacityNumberText = ($existingFields[4] -replace "GB", "").Trim()
    $freeNumberText = ($existingFields[5] -replace "GB", "").Trim()

    [double]::TryParse($capacityNumberText, [ref]$oldCapacityGb) | Out-Null
    [double]::TryParse($freeNumberText, [ref]$oldFreeGb) | Out-Null

    $usedGb = $oldCapacityGb - $oldFreeGb
    if ($usedGb -lt 0) { $usedGb = 0 }

    $newCapacityGb = Read-PositiveNumber "Enter new capacity in GB (must be >= used space)"

    if ($newCapacityGb -lt $usedGb) {
        Write-Host "New capacity cannot be smaller than used space (${usedGb} GB). Resize cancelled."
        return $ptable
    }

    $newFreeGb = $newCapacityGb - $usedGb
    $newFreePercent = Compute-FreePercent -CapacityGb $newCapacityGb -FreeGb $newFreeGb

    $existingFields[4] = "{0:N2} GB" -f $newCapacityGb
    $existingFields[5] = "{0:N2} GB" -f $newFreeGb
    $existingFields[6] = "{0:N2}%" -f $newFreePercent

    $ptable[$volumeKey] = Pack-PartitionRecord -TabCharacter $tabCharacter -Fields $existingFields

    Write-Host "Resized partition '$volumeKey'."
    return $ptable
}

function delete_partition {
    param($ptable)

    $rawVolumeInput = Read-Host "Enter volume to delete (e.g., C or C:)"
    $volumeKey = Normalize-VolumeKey $rawVolumeInput

    if (-not $ptable.ContainsKey($volumeKey)) {
        Write-Host "Partition '$volumeKey' does not exist."
        return $ptable
    }

    $null = $ptable.Remove($volumeKey)
    Write-Host "Deleted partition '$volumeKey'."

    return $ptable
}

function list_partitions {
    param($ptable)

    $tabCharacter = [char]9

    if ($ptable.Count -eq 0) {
        Write-Host "(No partitions to display.)"
        return
    }

    # change column widths, headers, and formatting
    $rowFormat = "{0,-8}{1,-10}{2,-10}{3,-18}{4,-14}{5,-14}{6,-10}{7,-18}{8,-10}"

    Write-Host ""
    Write-Host ($rowFormat -f "Volume", "Layout", "Type", "File System", "Status", "Capacity", "Free", "% Free", "Overhead")
    Write-Host ("-" * 110)

    foreach ($volumeKey in ($ptable.Keys | Sort-Object)) {
        $fields = Unpack-PartitionRecord -TabCharacter $tabCharacter -Packed $ptable[$volumeKey]

        $layout = $fields[0]
        $type = $fields[1]
        $fs = $fields[2]
        $status = $fields[3]
        $capacity = $fields[4]
        $free = $fields[5]
        $freePercent = $fields[6]
        $faultTolerance = $fields[7]
        $overhead = $fields[8]

        Write-Host ($rowFormat -f ("${volumeKey}:"), $layout, $type, $fs, $status, $capacity, $free, $freePercent, $overhead)
    }
}


################################################################
# Main program

# define empty hash table
$ptable = @{}

# define tab
$tabCharacter = [char]9

# intiialize user choice to empty ""
$userChoice = ""

# while user does not choose "quit", loop
while ($userChoice -ne "quit") {
	# output menu of options
    Write-Host ""
    Write-Host "Disk Partition Manager"
    Write-Host "create = Create a new partition"
    Write-Host "resize = Resize a partition"
    Write-Host "delete = Delete a partition"
    Write-Host "list   = List existing partitions"
    Write-Host "quit   = Quit"

	# prompt for user choice input
    $userChoice = (Read-Host "Enter choice").Trim().ToLower()

	# switch on user choice to respective function
    switch ($userChoice) {
        "create" { $ptable = create_partition $ptable }
        "resize" { $ptable = resize_partition $ptable }
        "delete" { $ptable = delete_partition $ptable }
        "list"   { list_partitions $ptable }
        "quit"   { Write-Host "Goodbye." }
        default  {
			# output message if illegal choice
            Write-Host "Illegal choice. Please try again."
        }
	} # end switch
} # end while
