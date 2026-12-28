import org.repwave.Counter;
public class Trace {
    public static void main(String[] args) {
        double[][] presets={{.2,1},{.12,1.15},{.2,1},{.18,1.3},{.2,1.1}};
        for(double[] preset:presets) for(int axis=0;axis<3;axis++) {
            Counter c=new Counter(preset[0],preset[1]);
            for(int i=0;i<=800;i++){
                double v=.55*Math.sin(Math.PI*i/50);
                c.push(i*.02,axis==0?v:0,axis==1?v:0,axis==2?v:0);
            }
            if(c.reps!=8)throw new AssertionError(c.reps);
        }
        Counter quiet=new Counter(.15,.9);
        for(int i=0;i<=500;i++)quiet.push(i*.02,.03,-.01,0);
        if(quiet.reps!=0)throw new AssertionError();
        System.out.println("Java fixtures passed");
    }
}
