import Foundation
public extension VehicleCapabilities {
 /// Pure permission evidence; BLE-only menu visibility never authorizes a cloud command.
 static func cheryFeatures(_ vehicle:JSON,permissions:JSON = .null)throws->JSON {
  guard vehicle.object != nil else {throw CheryError.invalidInput}
  let spec=try JSON.parse("{\"sunroof\":{\"remote\":[\"209\"],\"stsp_remote\":[\"00714\"],\"ble\":[\"1130\"],\"remote_actions\":{\"open\":\"20901\",\"vent\":\"20902\",\"close\":\"20903\"},\"ble_actions\":{\"open\":\"113001\",\"vent\":\"113002\",\"close\":\"113003\"},\"sdk_platforms\":[\"0\",\"2\"]},\"electric_tailgate\":{\"remote\":[\"207\"],\"stsp_remote\":[\"00717\"],\"ble\":[\"1127\"],\"remote_actions\":{\"open\":\"20701\",\"close\":\"20702\"},\"ble_actions\":{},\"sdk_platforms\":[\"0\",\"1\",\"2\"]},\"trunk_unlock\":{\"remote\":[\"20502\"],\"stsp_remote\":[],\"ble\":[\"100902\"],\"remote_actions\":{},\"ble_actions\":{},\"sdk_platforms\":[]}}").object!
  func code(_ v:JSON)->String?{if case .string(let s)=v{return !s.isEmpty && s.utf8.allSatisfy({$0>=48 && $0<=57}) ? s:nil};return integerCode(v)}
  var p=code(vehicle["platform"]);if !["0","1","2"].contains(p ?? ""){p=nil};let stsp=p=="2"
  let rows=stsp ? permissions["funs"].array : permissions.array
  var valid=p != nil && rows != nil && !(rows!.isEmpty) && rows!.count<=4096;var ids=Set<String>()
  if valid {for row in rows! {var c:String?;if stsp {if case .string(let s)=row["cmdCode"],!s.isEmpty,s.utf8.allSatisfy({($0>=48 && $0<=57)||($0>=65 && $0<=90)||($0>=97 && $0<=122)}){c=s}}else{c=code(row["id"])};guard let code=c,!ids.contains(code) else {valid=false;break};ids.insert(code)}}
  func codes(_ v:JSON)->[String]{v.array?.map{$0.text} ?? []}
  func listed(_ values:[String],_ available:Bool=true)->JSON {guard valid,available,!values.isEmpty else{return .null};return .bool(values.contains(where:{ids.contains($0)}))}
  func either(_ a:JSON,_ b:JSON)->JSON {if a == .bool(true) || b == .bool(true){return .bool(true)};return a == .bool(false) && b == .bool(false) ? .bool(false) : .null}
  func presence(_ value:JSON,_ max:Int=256)->JSON {guard case .string(let v)=value,v.utf8.count<=max,!v.unicodeScalars.contains(where:{$0.value<32 || $0.value==127}) else{return .null};let s=v.trimmingCharacters(in:.whitespacesAndNewlines);return .bool(!s.isEmpty && s != "0")}
  var features:[String:JSON]=[:]
  for (name,s) in spec {let rc=codes(stsp ? s["stsp_remote"] : s["remote"]),bc=stsp ? [] : codes(s["ble"]);let remote=listed(rc),ble=listed(bc,!stsp);var ra:[String:JSON]=[:],ba:[String:JSON]=[:];for(k,v) in s["remote_actions"].object ?? [:]{ra[k]=listed([v.text],!stsp)};for(k,v) in s["ble_actions"].object ?? [:]{ba[k]=listed([v.text],!stsp)}
   features[name] = .object(["remote_permission_codes":.array(rc.map{.string($0)}),"ble_permission_codes":.array(bc.map{.string($0)}),"remote_listed":remote,"ble_listed":ble,"any_channel_listed":either(remote,ble),"remote_actions":.object(ra),"ble_actions":.object(ba),"remote_sdk_supported":p.map{.bool(codes(s["sdk_platforms"]).contains($0))} ?? .null,"ble_sdk_supported":.bool(false),"hardware":.null,"executable":.null])}
  let kind=code(vehicle["sunroofType"]),dk=code(vehicle["dkType"]),address=presence(vehicle["bleMac"])
  let version:JSON = code(vehicle["dkVersion"]).map{.string($0)} ?? .null
  let bluetooth:JSON = .object(["dk_type":dk.map{.string($0)} ?? .null,"dk_version":version,"address_present":address,"host_present":presence(vehicle["hostName"]),"configuration_present":either(dk.map{.bool($0 != "0")} ?? .null,address),"hardware":.null,"account_authorized":.null,"device_registered":.null,"key_active":.null,"protocol_lookup_ready":.bool(false)])
  return .object(["schema_version":.number(1),"platform":p.map{.string($0)} ?? .null,"permission_source":.string(valid ? (stsp ? "stsp_funs":"id_list"):"unknown"),"permissions_valid":.bool(valid),"features":.object(features),"vehicle_configuration":.object(["sunroof_type":kind.map{.string($0)} ?? .null,"sunroof_kind":.string(kind=="1" ? "panoramic":kind=="0" ? "electric":"unknown"),"bluetooth_key":bluetooth])])
 }
}
