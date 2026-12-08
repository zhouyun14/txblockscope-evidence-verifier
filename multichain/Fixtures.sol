// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract PlainToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    constructor(uint256 supply) { balanceOf[msg.sender] = supply; }
    function approve(address spender,uint256 amount) external returns(bool) {
        allowance[msg.sender][spender]=amount; return true;
    }
    function transfer(address to,uint256 amount) external returns(bool) {
        balanceOf[msg.sender]-=amount; balanceOf[to]+=amount; return true;
    }
    function transferFrom(address from,address to,uint256 amount) external returns(bool) {
        allowance[from][msg.sender]-=amount;
        balanceOf[from]-=amount; balanceOf[to]+=amount; return true;
    }
}

// A course issuer controls confirmations and enrollments at its own payment entry.
contract IssuerGateway {
    address public immutable asset;
    address public immutable issuer;
    uint256 public source;
    uint256 public immutable threshold;
    bool public immutable adaptive;
    uint256 public immutable walletCap;
    uint256 public immutable totalCap;
    mapping(address=>bool) public listed;
    mapping(address=>bool) public enrolled;
    mapping(uint256=>uint256) public spent;
    mapping(uint256=>mapping(address=>uint256)) public used;
    struct Payment { address payer; address to; uint256 amount; uint256 at; uint8 status; }
    mapping(bytes32=>Payment) public payments;
    bool private busy;
    modifier exclusive(){require(!busy);busy=true;_;busy=false;}
    constructor(address token,uint256 age,bool caps,uint256 wallet,uint256 total) {
        asset=token;issuer=msg.sender;threshold=age;adaptive=caps;walletCap=wallet;totalCap=total;
    }
    function enroll(address who) external {require(msg.sender==issuer);enrolled[who]=true;}
    function confirm(uint256 height,address[] calldata additions) external {
        require(msg.sender==issuer && height>source && height<=block.number);
        source=height;
        for(uint256 i=0;i<additions.length;i++) listed[additions[i]]=true;
    }
    function move(bytes memory data) private {
        (bool ok,bytes memory value)=asset.call(data);
        require(ok && (value.length==0 || abi.decode(value,(bool))),"token movement failed");
    }
    function pay(bytes32 ref,address to,uint256 amount) external exclusive {
        bytes32 id=keccak256(abi.encode(msg.sender,ref));
        require(payments[id].status==0 && amount>0 && !listed[to]);
        bool hold;
        if(adaptive){
            uint256 age=source==0?type(uint256).max:block.number-source;
            if(age>3){
                hold=age>6 || !enrolled[to] || used[source][to]+amount>walletCap || spent[source]+amount>totalCap;
                if(!hold){used[source][to]+=amount;spent[source]+=amount;}
            }
        } else if(threshold>0) require(source>0 && block.number-source<=threshold,"stale");
        payments[id]=Payment(msg.sender,to,amount,block.number,hold?1:2);
        move(abi.encodeWithSignature("transferFrom(address,address,uint256)",msg.sender,hold?address(this):to,amount));
    }
    function release(bytes32 id) external exclusive {
        Payment storage p=payments[id];
        require(p.status==1 && block.number>p.at && source>p.at && block.number-source<=3);
        bool refund=listed[p.to] || !enrolled[p.to];
        p.status=refund?3:2;
        move(abi.encodeWithSignature("transfer(address,uint256)",refund?p.payer:p.to,p.amount));
    }
}
