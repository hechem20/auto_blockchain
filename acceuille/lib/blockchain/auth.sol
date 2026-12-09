// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract Auth {
    
    // ✅ 1. Mise à jour de la structure pour inclure 'wallet'
    struct Items {
        string email;
        string password;
        string role;
        string wallet; 
    }

    Items[] public ItemsInInventory; 

    // ✅ 2. Ajout du paramètre 'wallet' à la fonction d'inscription
    function addItem(string memory email, string memory password, string memory role, string memory wallet) public {
        ItemsInInventory.push(Items(email, password, role, wallet));
    }

    // ✅ 3. Mise à jour de la récupération pour renvoyer le wallet (Tableau de taille 4)
    function getUser(string memory email) public view returns (string[] memory) {
        
        string[] memory res = new string[](4); // Taille passée de 3 à 4
        
        for (uint256 k = 0; k < ItemsInInventory.length; k++) {
            if (keccak256(bytes(ItemsInInventory[k].email)) == keccak256(bytes(email))) {
                res[0] = ItemsInInventory[k].email;
                res[1] = ItemsInInventory[k].password;
                res[2] = ItemsInInventory[k].role;
                res[3] = ItemsInInventory[k].wallet; // Le wallet est à l'index 3
            }
        }
        return res;
    }
}