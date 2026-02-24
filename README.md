# AWS Client VPN (Terraform) 實作演練

本專案示範如何透過 **Terraform** 和 **Shell 腳本**，在 AWS 上從零開始建立一個 Client VPN 端點 (Endpoint)，讓遠端電腦能夠透過 OpenVPN 安全連線進入 AWS VPC 內部網路，並具備對外網際網路的存取能力。

## 專案網路與架構圖 (Architecture)

以下為本專案部屬的基礎網路架構設定圖。Client VPN 可讓連線的設備獲得 `10.10.x.x` 網段的 IP，並透過 Network Association 進入預設建立的 VPC (`10.0.0.0/16`) 公有子網路中，進而存取 AWS 資源或導流至 Internet Gateway 上網。

```mermaid
graph TD
    Client["💻 Client (OpenVPN)<br>IP: 10.10.x.x"] -- TLS Mutual Auth --> Endpoint["🛡️ AWS Client VPN Endpoint<br>Split Tunnel: Disabled"]
    
    subgraph "AWS Cloud - ap-northeast-1"
        subgraph "VPC (10.0.0.0/16)"
            Endpoint -- Network Association --> Subnet["🌐 Public Subnet (10.0.1.0/24)"]
            Subnet -- Default Route (0.0.0.0/0) --> IGW["🌍 Internet Gateway"]
            
            SG["🔒 Security Group (cvpn-sg)<br>Egress: 0.0.0.0/0"] -. Applies to .-> Endpoint
        end
        ACM["🪪 AWS Certificate Manager (ACM)<br>- Server Cert<br>- Client Cert"] -. Authenticates .-> Endpoint
    end
    
    IGW --> Internet(("🌍 Internet"))
```

---

## 核心設定與參數

*   **VPC 網段 (CIDR)**: `10.0.0.0/16`
*   **公有子網路網段**: `10.0.1.0/24`
*   **Client VPN 網段**: `10.10.0.0/22` (分配給 VPN 用戶端的虛擬 IP，不可與 VPC 網段重疊)。
*   **認證機制**: Mutual Authentication (交互身分認證) – 同時要求伺服器與用戶端憑證。
*   **分割通道 (Split Tunnel)**: 關閉 (`false`)。所有本機網路流量皆導向 VPN 隧道 (Full Tunnel)。
*   **DNS 伺服器**: 指派 `8.8.8.8` 與 `1.1.1.1` 供用戶端解析外部網址。

---

## 建立與佈署步驟 (Getting Started)

### 步驟 1：產生 TLS 憑證 (Server & Client)
在使用 Terraform 之前，必須先建立**私有 CA (Root Certificate Authority)**、**Server 憑證**以及**Client 憑證**。

我們使用 OpenVPN 的 `easy-rsa` 進行自動化簽發，腳本請參考 `certs.sh`。此腳本將會：
1. 自動下載 `easy-rsa`。
2. 初始化 PKI (Public Key Infrastructure)。
3. 產生免密碼 (`nopass`) 的 CA、Server 及 Client 憑證。
4. 統一匯出至本機的 `certs/` 目錄，供 Terraform 中的 ACM 取用。

#### 重要提醒：
> [!WARNING]
> Server 憑證建立時 (`build-server-full`)，Common Name (CN) 必須包含 Domain 特徵（例如 `server.domain.tld`），否則 AWS EC2 Client VPN 端點建立時會報錯 `Certificate does not have a domain`。

### 步驟 2：執行 Terraform 部署基礎設施
具備 `certs/` 目錄下的憑證後，即可初始化並套用基礎架構：

```bash
terraform init
terraform apply -auto-approve
```

此動作將會於 AWS 建立：
*   VPC、Subnet 及 Internet Gateway (IGW) 和路由表。
*   匯入伺服器與用戶端憑證至 AWS Certificate Manager (ACM)。
*   建立 Client VPN Endpoint 並附加 VPN 安全群組 (允許外部 `0.0.0.0/0` 存取)。
*   建立目標網路關聯 (Network Association)，將 Endpoint 綁定至指定 Subnet。
*   配置授權規則 (Authorization Rules) 與自動網路路由：
    *   允許存取 VPC 資源 (`10.0.0.0/16`)。
    *   允許存取網際網路 (`0.0.0.0/0`)。

### 步驟 3：匯出設定並注入 Client 憑證
Terraform 部署完畢後，可以使用 AWS CLI 匯出專屬的 VPN 組態檔 (`.ovpn`)。
下載下來的原始 OVPN 檔案內**不包含** Client 的私鑰與憑證內容，我們必須手動將其附加上去：

```bash
# 1. 取得 Endpoint ID
export VPN_ID=$(terraform output -raw client_vpn_endpoint_id)

# 2. 匯出 OVPN 設定檔
aws ec2 export-client-vpn-client-configuration \
    --client-vpn-endpoint-id $VPN_ID \
    --output text > client-vpn.ovpn

# 3. 注入本機產生的用戶端憑證 與 金鑰
echo "<cert>" >> client-vpn.ovpn
cat certs/client1.domain.tld.crt >> client-vpn.ovpn
echo "</cert>" >> client-vpn.ovpn
echo "<key>" >> client-vpn.ovpn
cat certs/client1.domain.tld.key >> client-vpn.ovpn
echo "</key>" >> client-vpn.ovpn
```

> [!TIP]
> **常見雷區：編碼問題** <br>
> 在 Windows/PowerShell 環境下合併 OVPN 檔案時，請注意檔案編碼必須是 **乾淨的 UTF-8 (不含 BOM)** 或 ASCII。若第一行包含 UTF-16 或 BOM 標籤，OpenVPN GUI 連線時將會出現無法解析的錯誤 (`exit code: 1`)。

### 步驟 4：安裝與連線測試
完成 OVPN 檔案的產生後：
1. 下載並安裝 **OpenVPN Connect** 或 **AWS Client VPN** 桌面端程式。
2. 匯入包含上述憑證內容的 `client-vpn.ovpn`。
3. 按下連線，即可順利透過 VPN 進入 AWS 網路並代理網際網路存取。

### 清理資源 (Clean Up)
實驗結束後，請記得透過 Terraform 銷毀資源，避免 AWS 產生額外費用：
```bash
terraform destroy -auto-approve
```
