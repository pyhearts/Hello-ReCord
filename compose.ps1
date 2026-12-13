param([string[]]$Tracks = @('meadow','cedar','orbit','coral','polar'))
Add-Type -TypeDefinition @'
using System;
using System.IO;
public class Music {
public static void Render(string folder,int bpm,int key,int song){
 double beat=60.0/bpm;
 double[] mix=new double[(int)(44100*(beat*132+1))];
 Random rng=new Random(17);
 Action<double,int,double,int,double> play=(start,n,len,type,vol)=>{
 double f=440*Math.Pow(2,(n+key-69)/12.0),lp=0;
 for(int j=0;j<44100*len;j++){
 double t=j/44100.0,p=t*f*6.2831853,r=t/len,w=0,noise=rng.NextDouble()*2-1;
 lp+=.27*(noise-lp);
 switch(type){
 case 0:w=Math.Sin(330*t+28*(1-Math.Exp(-45*t)))*Math.Exp(-12*t);break;
 case 1:w=(lp*2+.25*Math.Sin(1150*t))*Math.Exp(-20*t);break;
 case 2:w=(noise-lp)*Math.Exp(-43*t);break;
 case 3:w=Math.Sin(p)+.2*Math.Sin(2*p);break;
 case 4:w=(Math.Sin(p)+Math.Sin(p*1.004)+.35*Math.Sin(2*p))*.5*Math.Exp(-2*r);break;
 default:w=(Math.Sin(p+1.3*Math.Sin(2*p)*Math.Exp(-15*t))+.22*Math.Sin(3.01*p))*Math.Exp(-4*r);break;
 }
 int idx=(int)(start*44100)+j;
 double v=w*vol*Math.Min(1,t*(type<3?2000:240))*Math.Min(1,(len-t)*65);
 mix[idx]+=v;
 if(type==5)mix[idx+(int)(beat*33075)]+=v*.24;
 }
 };
 int[][] roots={new[]{41,43,40,45,41,43,48,48},new[]{45,41,48,43,45,40,41,43},new[]{48,40,41,43,45,43,41,43},new[]{41,40,45,43,41,48,43,43},new[]{40,45,41,48,40,41,45,43}};
 int[][] motifs={new[]{0,2,3,4,2,1,3,2},new[]{3,1,2,0,4,3,1,2},new[]{2,4,3,1,2,0,1,3},new[]{2,1,0,3,2,4,3,1},new[]{0,3,2,4,1,2,0,2}};
 for(int b=0;b<32;b++){
 int root=roots[song][b%8],third=root==40||root==45?3:4;
 int[] chord={root+12,root+12+third,root+19,root+23-(root==43||third==3?1:0),root+24};
 for(int k=0;k<4;k++)play(b*4*beat+.018*k,chord[k],beat*3.98,4,.085);
 for(int s=0;s<8;s++){
 double a=(b*4+s*.5)*beat;
 bool dense=b%16>=8;
 if(song>=3){
 bool sea=song==3;
 bool lead=sea ? (s%2==0 || s==5 || dense && (s==1 || s==7)) : (s%2==0 || s==3 || s==7 || dense);
 if(s==0 || s==4 || s==(sea?5:3) || dense && s==6)play(a,0,.32,0,.56);
 if(s%4==2)play(a,0,.23,1,.29);
 play(a,0,s%2==1?.14:.09,2,s%2==1?.085:.035);
 if(s==0||s==3||s==5||s==7)play(a,root-5+(s==5?7:0),beat*(s==0?1.23:.42),3,.20);
 if(lead){
 int tone=chord[motifs[song][(s+(b%4==3?2:0))%8]];
 play(a,tone+(sea?0:12),beat*(sea?1.8:.85),5,.23);
 if(dense)play(a,tone+(sea?12:0),beat*.7,4,.10);
 }
 continue;
 }
 if(s%2==0||b>=8)play(a,0,.12,2,s%2==0?.04:.095);
 if(s%4==2)play(a,0,.22,1,.32);
 if(s==0||s==4||s==3&&b%2==1||dense&&s%2==0)play(a,0,.35,0,.59);
 if(s==0||s==3||s==5||s==6)play(a,root-(root>44?12:0)+(s==5?7:0),beat*(s==0?1.3:.43),3,.21);
 if(s%2==0||s==3||dense)play(a,chord[motifs[song][(s+(b%4==3?3:0))%8]]+(b>=16&&b<24?0:12),beat*1.35,5,.215);
 }
 }
 using(BinaryWriter writer=new BinaryWriter(File.Create(folder+"/mix.raw")))foreach(double x in mix)writer.Write((short)(31000*Math.Tanh(x*1.5)));
 }
}
'@
foreach($f in $Tracks){
$i=[array]::IndexOf(@('meadow','cedar','orbit','coral','polar'),$f)
if($i -lt 0){throw "Unknown song $f"}
[Music]::Render("$PWD/songs/$f",@(108,126,144,118,156)[$i],@(0,2,-2,5,3)[$i],$i)
ffmpeg -loglevel error -y -f s16le -ar 44100 -ac 1 -i songs/$f/mix.raw -c:a libvorbis -q:a 6 songs/$f/song.ogg
if($LASTEXITCODE -eq 0){Remove-Item -LiteralPath "songs/$f/mix.raw"}
}
