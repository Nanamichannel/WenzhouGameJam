Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class TargetEffectPacker {
 public static int[][] Pack(string[] files,string output) {
  var tiles=new List<Bitmap>();var records=new List<int[]>();int x=2,y=2,row=0;
  foreach(var file in files)using(var image=new Bitmap(file)) {
   var data=image.LockBits(new Rectangle(0,0,image.Width,image.Height),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
   byte[] bytes=new byte[data.Stride*image.Height];Marshal.Copy(data.Scan0,bytes,0,bytes.Length);image.UnlockBits(data);
   int minx=image.Width,miny=image.Height,maxx=-1,maxy=-1;
   for(int py=0;py<image.Height;py++)for(int px=0;px<image.Width;px++)if(bytes[py*data.Stride+px*4+3]>1){minx=Math.Min(minx,px);miny=Math.Min(miny,py);maxx=Math.Max(maxx,px);maxy=Math.Max(maxy,py);}
   if(maxx<0){minx=0;miny=0;maxx=0;maxy=0;}
   minx=Math.Max(0,minx-2);miny=Math.Max(0,miny-2);maxx=Math.Min(image.Width-1,maxx+2);maxy=Math.Min(image.Height-1,maxy+2);
   int w=maxx-minx+1,h=maxy-miny+1;if(x+w+2>2048){x=2;y+=row+4;row=0;}
   records.Add(new int[]{x,y,w,h,minx,miny});tiles.Add(image.Clone(new Rectangle(minx,miny,w,h),PixelFormat.Format32bppArgb));x+=w+4;row=Math.Max(row,h);
  }
  using(var atlas=new Bitmap(2048,y+row+2,PixelFormat.Format32bppArgb))using(var draw=Graphics.FromImage(atlas)) {
   draw.CompositingMode=System.Drawing.Drawing2D.CompositingMode.SourceCopy;
   for(int i=0;i<tiles.Count;i++){draw.DrawImageUnscaled(tiles[i],records[i][0],records[i][1]);tiles[i].Dispose();}
   atlas.Save(output,ImageFormat.Png);Console.WriteLine(output+" "+atlas.Width+"x"+atlas.Height+" GPU="+(atlas.Width*atlas.Height*4/1048576.0).ToString("F2")+" MiB");
  }
  return records.ToArray();
 }
}
'@
$projectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$outputDir = Join-Path $projectRoot 'ui/art/target_effects'
New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
$manifest = @{}
foreach($entry in @(@('deploy','部署',650,630),@('tower','塔魔',640,630))) {
 $files = @(Get-ChildItem -LiteralPath (Join-Path $projectRoot ('Cailiao/UI/特效/'+$entry[1])) -Filter '*.png' | Sort-Object Name | ForEach-Object {$_.FullName})
 $rectangles = [TargetEffectPacker]::Pack($files,(Join-Path $outputDir ($entry[0]+'.png')))
 $manifest[$entry[0]] = @{atlas='res://ui/art/target_effects/'+$entry[0]+'.png';fps=60;anchor=@($entry[2],$entry[3]);frames=@($rectangles)}
}
[System.IO.File]::WriteAllText((Join-Path $outputDir 'manifest.json'),($manifest | ConvertTo-Json -Depth 8),[System.Text.UTF8Encoding]::new($false))
