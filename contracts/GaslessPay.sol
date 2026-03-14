// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract GaslessPay is AccessControl{
    struct SponsoredTx{
        address user;
        address target;
        bytes data;
        uint256 gasUsed;
        uint256 fee;
        address relayer;
        bool executed;
    }

    mapping(bytes32 => SponsoredTx) public transactions;
    mapping(address => uint256) public userAllowance;
    mapping(address => uint256) public relayerBalance;
    
    uint256 public gasPrice = 20 gwei;
    uint256 public feeMarkup = 10; // 10%

    bytes32 public constant RELAYER_ROLE = keccak256("RELAYER_ROLE");

    event TransactionSponsored(bytes32 indexed id, address user, uint256 fee);
    event AllowanceGranted(address indexed user, uint256 amount);
    event RelayerFunded(address indexed relayer, uint256 amount);

    constructor(address admin){
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(RELAYER_ROLE, admin);
    }

    function grantAllowance(address _user, uint256 _amount) external onlyRole(DEFAULT_ADMIN_ROLE){
        userAllowance[_user] += _amount;
        emit AllowanceGranted(_user, _amount);
    }

    function sponsorTx(address _user, address _target, bytes calldata _data, uint256 _gasLimit) external onlyRole(RELAYER_ROLE) returns(bytes32){
        require(userAllowance[_user] > 0, "No allowance");
        
        uint256 gasCost = _gasLimit * gasPrice;
        uint256 fee = gasCost + (gasCost * feeMarkup) / 100;
        require(userAllowance[_user] >= fee, "Insufficient allowance");

        bytes32 txId = keccak256(abi.encodePacked(_user, _target, _data, block.timestamp));
        
        transactions[txId] = SponsoredTx({
            user: _user,
            target: _target,
            data: _data,
            gasUsed: 0,
            fee: fee,
            relayer: msg.sender,
            executed: false
        });

        userAllowance[_user] -= fee;
        relayerBalance[msg.sender] += fee;

        emit TransactionSponsored(txId, _user, fee);
        return txId;
    }

    function executeTx(bytes32 _txId) external{
        SponsoredTx storage txn = transactions[_txId];
        require(!txn.executed, "Already executed");
        require(relayerBalance[txn.relayer] >= txn.fee, "Insufficient relayer balance");

        (bool success,) = txn.target.call(txn.data);
        require(success, "Execution failed");

        txn.executed = true;
        relayerBalance[txn.relayer] -= txn.fee;
        payable(txn.relayer).transfer(txn.fee);
    }

    function fundRelayer() external payable{
        relayerBalance[msg.sender] += msg.value;
        emit RelayerFunded(msg.sender, msg.value);
    }

    function withdrawRelayerBalance() external{
        uint256 balance = relayerBalance[msg.sender];
        require(balance > 0, "No balance");
        relayerBalance[msg.sender] = 0;
        payable(msg.sender).transfer(balance);
    }

    function setGasPrice(uint256 _gasPrice) external onlyRole(DEFAULT_ADMIN_ROLE){
        gasPrice = _gasPrice;
    }

    receive() external payable{}
}
