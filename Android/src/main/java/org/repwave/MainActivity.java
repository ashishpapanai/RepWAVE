package org.repwave;

import android.app.Activity;
import android.content.*;
import android.hardware.*;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import java.io.*;
import java.text.SimpleDateFormat;

public class MainActivity extends Activity implements SensorEventListener {
    LinearLayout page;
    SensorManager sensors;
    JSONArray catalog;
    JSONObject lift;
    TextView display;
    Counter counter;
    boolean recording, manual, raw;
    int count;
    long started,lastRep;
    // A set ends by itself after IDLE_END ms without a rep; the review saves itself after AUTOSAVE s unless touched.
    static final long IDLE_END=8000;
    static final int AUTOSAVE=5;
    final Handler ui=new Handler(Looper.getMainLooper());
    Runnable pending;
    double threshold;
    double[] gravity;
    String history="";
    static final String HEADER="timestamp,exercise,reps,weight_kg,rpe\n";

    public void onCreate(Bundle b){
        super.onCreate(b);
        sensors=(SensorManager)getSystemService(SENSOR_SERVICE);
        try(InputStream f=getAssets().open("catalog.json"); Scanner s=new Scanner(f,"UTF-8")){
            catalog=new JSONArray(s.useDelimiter("\\A").next());
        } catch(Exception e){throw new IllegalStateException(e);}
        history=getPreferences(0).getString("history","");
        home();
    }
    void reset(){
        ScrollView scroll=new ScrollView(this);
        page=new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        int pad=getResources().getDisplayMetrics().widthPixels/8;
        page.setPadding(pad,pad,pad,pad);
        scroll.addView(page);
        setContentView(scroll);
    }
    TextView text(String value){
        TextView v=new TextView(this);
        v.setText(value);v.setGravity(Gravity.CENTER);v.setTextSize(16);page.addView(v);return v;
    }
    void button(String value,Runnable run){
        Button b=new Button(this);b.setText(value);b.setAllCaps(false);
        b.setOnClickListener(v->run.run());page.addView(b);
    }
    EditText field(String hint){
        EditText f=new EditText(this);f.setHint(hint);f.setSingleLine();page.addView(f);return f;
    }
    void home(){
        reset();text("RepWave").setTextSize(23);
        EditText query=field("Exercise or muscle");
        button("Search",()->results(query.getText().toString(),0));
        button("Browse all",()->results("",0));
        button("Set history",()->{
            reset();button("Back",this::home);
            button("Share CSV text",()->{
                Intent share=new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,HEADER+history);
                if(share.resolveActivity(getPackageManager())!=null)startActivity(Intent.createChooser(share,"Share sets"));
                else text("Sharing unavailable");
            });
            text(history.isEmpty()?"No sets yet":history);
        });
    }
    void results(String q,int offset){
        reset();button("Home",this::home);
        if(offset>0)button("Previous",()->results(q,offset-20));
        int matches=0;
        for(int i=0;i<catalog.length();i++){
            JSONObject row=catalog.optJSONObject(i);
            String key=row.optString("name")+" "+row.optString("equipment")+" "+row.optString("primaryMuscles");
            if(!key.toLowerCase(Locale.ROOT).contains(q.trim().toLowerCase(Locale.ROOT)))continue;
            if(matches++<offset)continue;
            if(matches>offset+20){button("Next",()->results(q,offset+20));break;}
            button(row.optString("name"),()->{
                lift=row;manual="manual".equals(row.optString("profile"));
                threshold=row.optDouble("threshold");detail();
            });
        }
        if(matches==0)text("No match");
    }
    void detail(){
        reset();text(lift.optString("name"));text(lift.optString("motion"));
        if(manual) button("Try sensor anyway",()->{manual=false;detail();});
        if(!manual){
            text(String.format(Locale.US,"Peak %.2f g",threshold));
            button("− sensitivity",()->{threshold=Math.min(1,threshold+.05);detail();});
            button("+ sensitivity",()->{threshold=Math.max(.05,threshold-.05);detail();});
            button("Start counting",this::startSet);
        }
        button("Manual set",()->{started=System.currentTimeMillis();count=0;review(false);});
        button("Home",this::home);
        for(String key:new String[]{"equipment","level","primaryMuscles","secondaryMuscles","instructions","mistake","alternatives","progression"}){
            String value=lift.optString(key);
            JSONArray array=lift.optJSONArray(key);
            if(array!=null){value="";for(int j=0;j<array.length();j++)value+=array.optString(j)+"\n";}
            if(!value.isEmpty())text(key+"\n"+value+"\n");
        }
    }
    void startSet(){
        Sensor sensor=sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION);
        raw=sensor==null;gravity=null;
        if(raw)sensor=sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        if(sensor==null || !sensors.registerListener(this,sensor,20000)){
            text("Motion unavailable. Use manual set.");return;
        }
        counter=new Counter(threshold,lift.optDouble("cooldown"));
        recording=true;started=System.currentTimeMillis();lastRep=started;
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        reset();display=text("0");display.setTextSize(40);
        button("End set",this::stopSet);
    }
    public void onSensorChanged(SensorEvent event){
        if(!recording)return;
        double x=event.values[0]/9.80665,y=event.values[1]/9.80665,z=event.values[2]/9.80665;
        if(raw){
            if(gravity==null)gravity=new double[]{x,y,z};
            gravity[0]+=.025*(x-gravity[0]);gravity[1]+=.025*(y-gravity[1]);gravity[2]+=.025*(z-gravity[2]);
            x-=gravity[0];y-=gravity[1];z-=gravity[2];
        }
        int prior=counter.reps;
        counter.push(event.timestamp/1e9,x,y,z);
        if(prior!=counter.reps){display.setText(String.valueOf(counter.reps));lastRep=System.currentTimeMillis();}
        if(counter.reps>0 && System.currentTimeMillis()-lastRep>IDLE_END)stopSet();
    }
    public void onAccuracyChanged(Sensor sensor,int accuracy){}
    void stopSet(){
        if(!recording)return;
        sensors.unregisterListener(this);recording=false;
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        count=counter.reps;review(true);
    }
    protected void onPause(){if(recording)stopSet();cancelAutosave();super.onPause();}
    void cancelAutosave(){if(pending!=null)ui.removeCallbacks(pending);pending=null;}
    /** Last kg and RPE logged for this exercise, so a repeat set needs no typing. */
    String[] lastFor(String name){
        String quoted="\""+name.replace("\"","\"\"")+"\",";
        for(String line:history.split("\n")){
            int at=line.indexOf(quoted);
            if(at<0)continue;
            String[] tail=line.substring(at+quoted.length()).split(",",-1);
            if(tail.length>=3)return new String[]{tail[1],tail[2]};
        }
        return null;
    }
    void review(boolean sensed){
        cancelAutosave();
        reset();display=text(count+" reps");
        button("+1",()->{cancelAutosave();display.setText(++count+" reps");});
        button("−1",()->{cancelAutosave();count=Math.max(0,count-1);display.setText(count+" reps");});
        EditText kg=field("kg (optional)"),rpe=field("RPE 1–10");
        String[] last=lastFor(lift.optString("name"));
        if(last!=null){kg.setText(last[0]);rpe.setText(last[1]);}
        View.OnFocusChangeListener stop=(v,focused)->{if(focused)cancelAutosave();};
        kg.setOnFocusChangeListener(stop);rpe.setOnFocusChangeListener(stop);
        Button save=new Button(this);save.setAllCaps(false);save.setText("Save");page.addView(save);
        Runnable commit=()->{
            String w=kg.getText().toString().trim(),r=rpe.getText().toString().trim();
            if(count<1 || !valid(w,0,1000)||!valid(r,1,10)){text("Check reps, kg and RPE");return;}
            SimpleDateFormat fmt=new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'",Locale.US);
            fmt.setTimeZone(TimeZone.getTimeZone("UTC"));
            String row=fmt.format(new Date(started))+",\""+lift.optString("name").replace("\"","\"\"")+"\","+count+","+w+","+r+"\n";
            history=row+history;getPreferences(0).edit().putString("history",history).apply();
            Toast.makeText(this,"Saved "+count+" reps",Toast.LENGTH_SHORT).show();
            if(sensed)detail();else home();
        };
        save.setOnClickListener(v->{cancelAutosave();commit.run();});
        button("Discard",()->{cancelAutosave();home();});
        // Sensor sets save themselves after a short countdown; any touch on the review cancels it.
        if(sensed && count>0){
            int[] left={AUTOSAVE};
            pending=new Runnable(){public void run(){
                if(left[0]<=0){pending=null;commit.run();return;}
                save.setText("Save · auto in "+left[0]--+" s");
                ui.postDelayed(this,1000);
            }};
            ui.post(pending);
        }
    }
    boolean valid(String value,double low,double high){
        return value.isEmpty() || (value.matches("[0-9]+([.][0-9]+)?") && Double.parseDouble(value)>=low && Double.parseDouble(value)<=high);
    }
}
