// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract CarChain {

    struct Car {
        string vin;
        string brand;
        string model;
        string color;
        string fuelType;
        string transmission;
        string bodyType;
        uint16 horsePower;
        uint16 year;
        uint256 manufactureDate;
        address manufacturer;
        bool isRegistered;
        uint256 mileage;
    }

    struct ServiceLog {
        uint256 date;
        uint256 mileage;
        string serviceType;
        string notes;
        address mechanic;
    }

    struct SaleAd {
        uint256 price;
        string phone;
        uint256 mileage;
        string description;
        string image;
        bool isActive;
        address seller;
        string email;
    }

    struct OwnershipRecord {
        address owner;
        uint256 purchaseDate;
        uint256 purchasePrice;
    }

    struct SaleInfo {
        uint256 salePrice;
        uint256 saleDate;
        address buyer;
        address seller;
        bool isSold;
    }

    mapping(string => Car) private cars;
    mapping(string => ServiceLog[]) public carHistory;
    mapping(string => SaleAd) public carAds;
    mapping(string => OwnershipRecord[]) public ownershipHistory;
    mapping(string => SaleInfo) public saleInfo;
    mapping(address => uint256) public purchaseCount;
    string[] public allVins;
    mapping(string => bool) private vinExists;

    event CarRegistered(string indexed vin, string brand, string model, uint256 timestamp);
    event ServiceLogged(string indexed vin, uint256 newMileage, string serviceType, string notes, uint256 timestamp);
    event AdPosted(string indexed vin, uint256 price, address seller);
    event AdRemoved(string indexed vin);
    event CarSold(string vin, address indexed seller, address indexed buyer, uint256 price, uint256 timestamp);
    event OwnershipTransferred(string indexed vin, address indexed previousOwner, address indexed newOwner, uint256 timestamp);

    function registerCar(
        string memory _vin,
        string memory _brand,
        string memory _model,
        string memory _color,
        string memory _fuelType,
        string memory _transmission,
        string memory _bodyType,
        uint16 _horsePower,
        uint16 _year
    ) public {
        require(!vinExists[_vin], "VIN exists");
        require(bytes(_vin).length > 0, "Empty VIN");
        require(bytes(_brand).length > 0, "Empty brand");
        require(bytes(_model).length > 0, "Empty model");

        cars[_vin] = Car(
            _vin, _brand, _model, _color, _fuelType, _transmission, _bodyType,
            _horsePower, _year, block.timestamp, msg.sender, true, 0
        );

        vinExists[_vin] = true;
        allVins.push(_vin);

        ownershipHistory[_vin].push(OwnershipRecord(msg.sender, block.timestamp, 0));

        emit CarRegistered(_vin, _brand, _model, block.timestamp);
    }

    function addServiceLog(
        string memory _vin,
        uint256 _newMileage,
        string memory _serviceType,
        string memory _notes
    ) public {
        require(vinExists[_vin], "Not found");
        require(_newMileage >= cars[_vin].mileage, "Mileage fraud");
        require(bytes(_serviceType).length > 0, "Empty type");

        cars[_vin].mileage = _newMileage;

        carHistory[_vin].push(ServiceLog(
            block.timestamp, _newMileage, _serviceType, _notes, msg.sender
        ));

        emit ServiceLogged(_vin, _newMileage, _serviceType, _notes, block.timestamp);
    }

    function postAd(
        string memory _vin,
        uint256 _price,
        uint256 _mileage,
        string memory _phone,
        string memory _description,
        string memory _image,
        string memory _email
    ) public {
        require(vinExists[_vin], "Not found");
        require(_price > 0, "Price 0");
        require(bytes(_phone).length > 0, "No phone");

        if (carAds[_vin].isActive) {
            require(carAds[_vin].seller == msg.sender, "Not seller");
        }

        carAds[_vin] = SaleAd(
            _price, _phone, _mileage, _description, _image, true, msg.sender, _email
        );

        emit AdPosted(_vin, _price, msg.sender);
    }

    function removeAd(string memory _vin) public {
        require(carAds[_vin].isActive, "No ad");
        require(carAds[_vin].seller == msg.sender, "Not seller");

        carAds[_vin].isActive = false;
        emit AdRemoved(_vin);
    }

    function buyCar(string memory _vin, uint256 _price) public {
        require(vinExists[_vin], "Not found");
        require(carAds[_vin].isActive, "No ad");
        require(carAds[_vin].seller != msg.sender, "Already owner");
        require(_price >= carAds[_vin].price, "Price low");

        address previousOwner = carAds[_vin].seller;
        carAds[_vin].isActive = false;

        saleInfo[_vin] = SaleInfo(_price, block.timestamp, msg.sender, previousOwner, true);
        ownershipHistory[_vin].push(OwnershipRecord(msg.sender, block.timestamp, _price));
        purchaseCount[msg.sender] += 1;

        emit CarSold(_vin, previousOwner, msg.sender, _price, block.timestamp);
        emit OwnershipTransferred(_vin, previousOwner, msg.sender, block.timestamp);
        emit AdRemoved(_vin);
    }

    function getOwnerCount(string memory _vin) public view returns (uint256) {
        return ownershipHistory[_vin].length;
    }

    function getCurrentOwner(string memory _vin) public view returns (address) {
        uint256 len = ownershipHistory[_vin].length;
        require(len > 0, "No owner");
        return ownershipHistory[_vin][len - 1].owner;
    }

    function getOwnershipHistory(string memory _vin) public view returns (OwnershipRecord[] memory) {
        return ownershipHistory[_vin];
    }

    function isCarSold(string memory _vin) public view returns (bool) {
        return saleInfo[_vin].isSold;
    }

    function getSaleInfo(string memory _vin) public view returns (SaleInfo memory) {
        return saleInfo[_vin];
    }

    function getPurchaseCount(address _user) public view returns (uint256) {
        return purchaseCount[_user];
    }

    function getCar(string memory _vin) public view returns (
        string memory brand, string memory model, string memory color,
        string memory fuelType, string memory transmission, string memory bodyType,
        uint16 horsePower, uint16 year, uint256 manufactureDate,
        address manufacturer, uint256 mileage, bool exists
    ) {
        if (!vinExists[_vin]) {
            return ("", "", "", "", "", "", 0, 0, 0, address(0), 0, false);
        }
        Car memory c = cars[_vin];
        return (
            c.brand, c.model, c.color, c.fuelType, c.transmission, c.bodyType,
            c.horsePower, c.year, c.manufactureDate, c.manufacturer, c.mileage, c.isRegistered
        );
    }

    function getCarDetails(string memory _vin) public view returns (
        string memory brand, string memory model, string memory color,
        string memory fuelType, uint16 horsePower, uint16 year,
        uint256 manufactureDate, uint256 mileage, bool exists
    ) {
        require(vinExists[_vin], "Not found");
        Car memory c = cars[_vin];
        return (
            c.brand, c.model, c.color, c.fuelType,
            c.horsePower, c.year, c.manufactureDate, c.mileage, c.isRegistered
        );
    }

    function getAd(string memory _vin) public view returns (
        uint256 price, uint256 mileage, string memory phone,
        string memory description, string memory image,
        bool isActive, address seller, string memory email
    ) {
        SaleAd memory ad = carAds[_vin];
        return (ad.price, ad.mileage, ad.phone, ad.description, ad.image, ad.isActive, ad.seller, ad.email);
    }

    function getCarHistory(string memory _vin) public view returns (ServiceLog[] memory) {
        return carHistory[_vin];
    }

    function getAllVinsCount() public view returns (uint256) {
        return allVins.length;
    }

    function getVinByIndex(uint256 index) public view returns (string memory) {
        require(index < allVins.length, "OOB");
        return allVins[index];
    }

    function getCarCount() public view returns (uint256) {
        return allVins.length;
    }

    function isCarRegistered(string memory _vin) public view returns (bool) {
        return vinExists[_vin];
    }

    function getServiceLogCount(string memory _vin) public view returns (uint256) {
        return carHistory[_vin].length;
    }

    function getLatestServiceLog(string memory _vin) public view returns (ServiceLog memory) {
        uint256 len = carHistory[_vin].length;
        require(len > 0, "No logs");
        return carHistory[_vin][len - 1];
    }

    function getTotalMileage(string memory _vin) public view returns (uint256) {
        return cars[_vin].mileage;
    }

    function updateCarMileage(string memory _vin, uint256 _newMileage) public {
        require(vinExists[_vin], "Not found");
        require(msg.sender == cars[_vin].manufacturer || msg.sender == carAds[_vin].seller, "Not owner");
        require(_newMileage >= cars[_vin].mileage, "Decrease");
        cars[_vin].mileage = _newMileage;
    }

    function getAllActiveAds() public view returns (string[] memory) {
        uint256 activeCount = 0;
        for (uint256 i = 0; i < allVins.length; i++) {
            if (carAds[allVins[i]].isActive && !saleInfo[allVins[i]].isSold) {
                activeCount++;
            }
        }

        string[] memory activeVins = new string[](activeCount);
        uint256 index = 0;
        for (uint256 i = 0; i < allVins.length; i++) {
            if (carAds[allVins[i]].isActive && !saleInfo[allVins[i]].isSold) {
                activeVins[index] = allVins[i];
                index++;
            }
        }
        return activeVins;
    }
}