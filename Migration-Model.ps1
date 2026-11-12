if(-not ('KittyMigrationRow' -as [type])) {
 Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
public sealed class KittyMigrationRow : INotifyPropertyChanged {
 public event PropertyChangedEventHandler PropertyChanged;
 public string Name {get;set;}
 public string Source {get;set;}
 public long Bytes {get;set;}
 public string SizeText {get;set;}
 public string Kind {get;set;}
 public string Modified {get;set;}
 private bool selected;
 private string state="待确认";
 private string destination="";
 public bool CanSelect {get{return !state.StartsWith("已迁移",StringComparison.Ordinal);}}
 public bool Selected {get{return selected;}set{bool next=CanSelect && value;if(next==selected)return;selected=next;Notify("Selected");}}
 public string State {get{return state;}set{if(state==value)return;state=value??"";if(!CanSelect){selected=false;Notify("Selected");}Notify("State");Notify("CanSelect");}}
 public string Destination {get{return destination;}set{destination=value??"";Notify("Destination");}}
 private void Notify(string name){PropertyChangedEventHandler handler=PropertyChanged;if(handler!=null)handler(this,new PropertyChangedEventArgs(name));}
}
'@
}
function ConvertTo-MigrationRow($item) {
 if($item -is [KittyMigrationRow]){return $item}
 $row=New-Object KittyMigrationRow
 $row.Name=if($item.Name){[string]$item.Name}else{[IO.Path]::GetFileName([string]$item.Source)}
 $row.Source=[string]$item.Source;$row.Bytes=[long]$item.Bytes;$row.SizeText=Format-Space $row.Bytes
 $row.Kind=[string]$item.Kind;$row.Modified=[string]$item.Modified;$row.Destination=[string]$item.Destination
 if($item.State){$row.State=[string]$item.State}
 $row.Selected=[bool]$item.Selected
 return $row
}
function Set-MigrationItems($items) {
 $collection=New-Object 'System.Collections.ObjectModel.ObservableCollection[KittyMigrationRow]'
 foreach($item in @($items)){if($null -ne $item){$collection.Add((ConvertTo-MigrationRow $item))}}
 $Files.ItemsSource=$collection
 Refresh-MigrationSelection
}
function Refresh-MigrationSelection {
 $selected=@($Files.ItemsSource | Where-Object {$_.Selected -and $_.CanSelect})
 [long]$total=0;foreach($item in $selected){$total+=$item.Bytes}
 $SelectionText.Text="已选择 $($selected.Count) 个文件 · $(Format-Space $total)"
 $ChooseAndMove.IsEnabled=($selected.Count -gt 0 -and -not $script:batch -and -not $script:fileJob)
}
