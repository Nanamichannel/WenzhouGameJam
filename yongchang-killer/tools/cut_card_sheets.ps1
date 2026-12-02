param([switch]$GoldOnly)

Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class CardSheetCutter {
 public static void Cut(string source, string target, int cols, int rows, string[] ids) {
  using(var sheet=new Bitmap(source)) {
   // The revised gold sheet has a four-pixel gray export strip above its paper background.
   if(cols==4 && sheet.GetPixel(0,0).ToArgb()==Color.FromArgb(128,128,128).ToArgb()) {
    using(var draw=Graphics.FromImage(sheet))
    using(var brush=new SolidBrush(sheet.GetPixel(10,20))) draw.FillRectangle(brush,0,0,sheet.Width,4);
   }
   for(int n=0;n<ids.Length;n++) {
    int x0=(int)Math.Round((double)(n%cols)*sheet.Width/cols), y0=(int)Math.Round((double)(n/cols)*sheet.Height/rows);
    int w=(int)Math.Round((double)(n%cols+1)*sheet.Width/cols)-x0, h=(int)Math.Round((double)(n/cols+1)*sheet.Height/rows)-y0;
    if(cols==5){int col=n%cols;x0=col==0?0:855+(col-1)*820;w=(col==4?sheet.Width:855+col*820)-x0;}
    using(var tile=sheet.Clone(new Rectangle(x0,y0,w,h),PixelFormat.Format32bppArgb)) {
     var data=tile.LockBits(new Rectangle(0,0,w,h),ImageLockMode.ReadWrite,PixelFormat.Format32bppArgb);
     byte[] pixels=new byte[data.Stride*h]; Marshal.Copy(data.Scan0,pixels,0,pixels.Length);
     int b=pixels[0],g=pixels[1],r=pixels[2]; bool[] outside=new bool[w*h]; int[] queue=new int[w*h]; int head=0,tail=0;
     Action<int> visit=(i)=>{ if(outside[i])return; int p=(i/w)*data.Stride+(i%w)*4;
      if(Math.Abs(pixels[p]-b)>24 || Math.Abs(pixels[p+1]-g)>24 || Math.Abs(pixels[p+2]-r)>24)return;
      outside[i]=true; queue[tail++]=i; };
     if(pixels[3]==0) {
      // Authored transparent sheets already have a clean mask. Preserve the white paper rim.
      for(int y=0;y<h;y++)for(int x=0;x<w;x++)outside[y*w+x]=pixels[y*data.Stride+x*4+3]==0;
     } else {
      for(int x=0;x<w;x++){visit(x);visit((h-1)*w+x);} for(int y=0;y<h;y++){visit(y*w);visit(y*w+w-1);}
      while(head<tail){int i=queue[head++],x=i%w,y=i/w;if(x>0)visit(i-1);if(x<w-1)visit(i+1);if(y>0)visit(i-w);if(y<h-1)visit(i+w);}
     }
     int minx=w,miny=h,maxx=0,maxy=0;
     for(int y=0;y<h;y++)for(int x=0;x<w;x++){int p=y*data.Stride+x*4;if(outside[y*w+x])pixels[p+3]=0;
      else {minx=Math.Min(minx,x);maxx=Math.Max(maxx,x);miny=Math.Min(miny,y);maxy=Math.Max(maxy,y);}}
     Marshal.Copy(pixels,0,data.Scan0,pixels.Length);tile.UnlockBits(data);
     using(var art=new Bitmap(672,846,PixelFormat.Format32bppArgb)) {
      using(var draw=Graphics.FromImage(art)){draw.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
       float fit=Math.Min(624f/(maxx-minx+1),798f/(maxy-miny+1));float aw=(maxx-minx+1)*fit,ah=(maxy-miny+1)*fit;
       draw.DrawImage(tile,new RectangleF((672-aw)/2,(846-ah)/2,aw,ah),new RectangleF(minx,miny,maxx-minx+1,maxy-miny+1),GraphicsUnit.Pixel);}
      var ad=art.LockBits(new Rectangle(0,0,672,846),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
      byte[] ap=new byte[ad.Stride*846];Marshal.Copy(ad.Scan0,ap,0,ap.Length);art.UnlockBits(ad);
      float[] alpha=new float[672*846];for(int y=0;y<846;y++)for(int x=0;x<672;x++)alpha[y*672+x]=ap[y*ad.Stride+x*4+3]/255f;
      for(int pass=0;pass<3;pass++){float[] temp=new float[alpha.Length];float[] next=new float[alpha.Length];int radius=5;
       for(int y=0;y<846;y++){float sum=0;for(int x=-radius;x<672;x++){if(x+radius<672)sum+=alpha[y*672+x+radius];if(x-radius-1>=0)sum-=alpha[y*672+x-radius-1];if(x>=0)temp[y*672+x]=sum/(radius*2+1);}}
       for(int x=0;x<672;x++){float sum=0;for(int y=-radius;y<846;y++){if(y+radius<846)sum+=temp[(y+radius)*672+x];if(y-radius-1>=0)sum-=temp[(y-radius-1)*672+x];if(y>=0)next[y*672+x]=sum/(radius*2+1);}}alpha=next;}
      using(var final=new Bitmap(672,846,PixelFormat.Format32bppArgb)) {
       var fd=final.LockBits(new Rectangle(0,0,672,846),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);byte[] fp=new byte[fd.Stride*846];
       for(int y=9;y<846;y++)for(int x=8;x<672;x++){int p=y*fd.Stride+x*4;fp[p]=18;fp[p+1]=23;fp[p+2]=39;fp[p+3]=(byte)(alpha[(y-9)*672+x-8]*44);}
       Marshal.Copy(fp,0,fd.Scan0,fp.Length);final.UnlockBits(fd);using(var draw=Graphics.FromImage(final))draw.DrawImageUnscaled(art,0,0);
       final.Save(System.IO.Path.Combine(target,ids[n]+".png"),ImageFormat.Png);
      }
     }
     Console.WriteLine(ids[n]+" sheet cell "+(n%cols+1)+","+(n/cols+1)+" bounds "+minx+","+miny+","+(maxx-minx+1)+","+(maxy-miny+1));
    }
   }
  }
 }
}
'@
$artRoot = Join-Path $PSScriptRoot '../Cailiao/UI/卡牌'
$output = Join-Path $artRoot '独立卡面'
New-Item -ItemType Directory -Path $output -Force | Out-Null
if (-not $GoldOnly) {
 [CardSheetCutter]::Cut((Join-Path $artRoot '十五张蓝.png'), $output, 5, 3, @('B19','B21','B12','B22','B20','B09','B17','B15','B13','B11','B18','B14','B10','B16','B23'))
}
[CardSheetCutter]::Cut((Join-Path $artRoot '八张金2.png'), $output, 4, 2, @('B04','B07','B08','B01','B05','B02','B06','B03'))
