package org.repwave;

public final class Counter {
    final double height, gap;
    final double[] smooth=new double[3], energy=new double[3], peak=new double[3], at=new double[3];
    double last=-100, previous=-100;
    public int reps;
    public Counter(double h,double g){height=h;gap=g;}
    public void push(double t,double x,double y,double z){
        if(t<=previous)return;
        double dt=t-previous;
        previous=t;
        int axis=0;
        for(int i=0;i<3;i++){
            if(dt>.25) smooth[i]=energy[i]=peak[i]=0;
            double v=i==0?x:i==1?y:z;
            smooth[i]+=.2*(v-smooth[i]);
            energy[i]=.993*energy[i]+.007*smooth[i]*smooth[i];
            if(smooth[i]>=height && smooth[i]>peak[i]){peak[i]=smooth[i];at[i]=t;}
            if(energy[i]>energy[axis])axis=i;
        }
        for(int i=0;i<3;i++)if(peak[i]>0 && smooth[i]<height*.55){
            if(i==axis && at[i]-last>=gap){reps++;last=at[i];}
            peak[i]=0;
        }
    }
}
