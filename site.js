const $ = (selector, root = document) => root.querySelector(selector);
const all = (selector, root = document) => [...root.querySelectorAll(selector)];
const svg = name => '<svg aria-hidden="true"><use href="#i-' + name + '"/></svg>';
const toggle = $('#theme');
function paintTheme(night) {
  document.documentElement.classList.toggle('night', night);
  toggle.title = night ? '切换到日景' : '切换到夜景';
  toggle.setAttribute('aria-label',toggle.title);
  $('use',toggle).setAttribute('href',night ? '#sun' : '#moon');
  $('meta[name="theme-color"]').content = night ? '#08091a' : '#f2f4ff';
  window.dispatchEvent(new Event('skychange'));
}
try { paintTheme(localStorage.getItem('campus-theme') !== 'day'); } catch { paintTheme(true); }
toggle.onclick = () => {
  const night = !document.documentElement.classList.contains('night');
  paintTheme(night);
  try { localStorage.setItem('campus-theme',night?'night':'day'); } catch {}
};
const menu = $('#menu');
const closeNav = () => menu.setAttribute('aria-expanded','false');
menu.onclick = () => menu.setAttribute('aria-expanded',String(menu.getAttribute('aria-expanded')!=='true'));
document.addEventListener('click',e=>{if(!menu.contains(e.target)) closeNav();});
const nav = all('.section-nav a');
const topLink = $('.to-top');
function updateNav() {
  topLink.hidden = scrollY < innerHeight;
  const active = nav.filter(a => $(a.hash).getBoundingClientRect().top < 145).pop();
  for (const a of nav) {
    if (a===active) a.setAttribute('aria-current','location');
    else a.removeAttribute('aria-current');
  }
}
addEventListener('scroll',updateNav,{passive:true});
addEventListener('resize',updateNav);
updateNav();

const cards = all('[data-service]');
const search = $('#feature-search');
const controls = all('[data-filter]');
const sheet = $('#sheet');
const lookup = key => cards.find(c=>c.dataset.service===key);
const title = card => $('h3',card).textContent;
const guide = key => {
  const btn = document.createElement('button');
  btn.className = 'guide';
  btn.innerHTML = title(lookup(key)) + svg('right');
  btn.onclick = () => openSheet(lookup(key));
  return btn;
};
function openSheet(card) {
  const content = $('.sheet-inner');
  const detail = $('details',card);
  content.replaceChildren(...all(':scope > :is(.service-meta,h3,p,.service-extra)',card).map(n=>n.cloneNode(true)));
  $('h3', content).id = 'sheet-title';
  const explain = document.createElement('section');
  const q = document.createElement('h4');
  q.textContent = $('summary',detail).textContent;
  explain.append(q,...all(':scope > :not(summary)',detail).map(n=>n.cloneNode(true)));
  content.append(explain);
  const entry = document.querySelector('[data-scene="'+card.dataset.service+'"]');
  if(entry){
    const demo=document.createElement('button');
    demo.className='guide';
    demo.textContent='在客户端演示中试试 →';
    demo.onclick=()=>{sheet.close();entry.click();document.getElementById('preview').scrollIntoView();};
    content.append(demo);
  }
  const connections = $('.connect',content);
  for(const key of connections.dataset.to.split(',')) connections.append(guide(key));
  if (!sheet.open) sheet.showModal();
  sheet.scrollTop=0;
  $('form button',sheet).focus({preventScroll:true});
}
sheet.addEventListener('click',e=>{
  const r=sheet.getBoundingClientRect();
  if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom) sheet.close();
});
for (const card of cards) {
  const open = document.createElement('button');
  open.className = 'open-detail';
  open.setAttribute('aria-label','了解'+title(card));
  open.setAttribute('aria-haspopup','dialog');
  open.innerHTML = svg('plus');
  open.onclick = () => openSheet(card);
  card.append(open);
}
let category='all';
const normalize = str => str.toLowerCase().replace(/\s+/g,'');
const index = new Map(cards.map(c=>[c,normalize(c.textContent)]));
function filter() {
  const query = normalize(search.value);
  const results = cards.filter(card=>(category==='all'||card.dataset.category===category) && index.get(card).includes(query));
  const exact = results.find(c=>normalize(title(c))===query);
  const ordered = exact ? [exact,...cards.filter(c=>c!==exact)] : cards;
  const grid=$('#catalog');
  if(grid.firstElementChild!==ordered[0]) grid.append(...ordered);
  for (const c of cards) c.hidden=!results.includes(c);
  for (const b of controls) b.setAttribute('aria-pressed',String(category===b.dataset.filter));
  $('#feature-count').textContent='展示 '+results.length+' / '+cards.length+' 项功能';
  $('#no-features').hidden=results.length>0;
  $('#clear-search').hidden=!query && category==='all';
}
function reset() { category='all'; search.value=''; filter(); }
for(const btn of controls) btn.onclick=()=>{category=btn.dataset.filter; filter();};
for(const a of all('a[href="#features"]')) {
  a.onclick = event => {
    if(!a.dataset.find) { reset(); return; }
    const card=cards.find(c=>title(c)===a.dataset.find);
    if(card) {event.preventDefault(); openSheet(card);}
  };
}
$('#clear-search').onclick=$('#reset-filters').onclick=()=>{reset();search.focus();};
search.oninput=filter;
document.addEventListener('keydown',e=>{
  if(e.key==='Escape') closeNav();
  if(e.key==='/' && !sheet.open && !e.ctrlKey && !e.metaKey && !e.altKey && !e.target.matches('input,textarea')) {
    e.preventDefault();search.focus();search.select();
  }
});
$('.catalog-controls').hidden=false;
document.documentElement.classList.add('interactive');
filter();

// Web-only illustrations with fictional data. No campus requests.
const lab=$('#lab');
function field(id,label,value,max=100,step=1,min=0) {
  return '<label class="slider" for="'+id+'">'+label+'<output for="'+id+'"></output>'+
    '<input id="'+id+'" type="range" min="'+min+'" max="'+max+'" step="'+step+'" value="'+value+'"></label>';
}
function number(id,suffix='') {
  const input=$('#'+id);
  const value=input.valueAsNumber;
  $('output',input.parentElement).value=value+suffix;
  input.style.setProperty('--fill',(value-input.min)/(input.max-input.min)*100+'%');
  return value;
}
function result(label,amount,hint) {
  return '<div class="result"><small>'+label+'</small><strong>'+amount+'</strong><p>'+hint+'</p></div>';
}
const demos=[
  {
    id:'schedule', icon:'clock', name:'调休课表', heading:'周六补课，照哪天上？',
    source:'教务系统按周提供课表，放假与补课另见校历。遇到调休，需要同时核对日期和被补的课程。',
    plus:'客户端先看当天的校历事件，再决定显示哪天的课程。切换三种模拟日期，看看课表如何变化。',
    links:['schedule','calendar'],
    init(panel) {
      panel.innerHTML='<div class="segments">'+['普通周三','假期周三','补课周六'].map((name,i)=>'<button data-day="'+i+'">'+name+'</button>').join('')+'</div><div class="schedule-result" aria-live="polite"></div>';
      const courses=[
        [['08:00','高等数学','三教 201'],['10:00','微观经济学','一教 305'],['14:00','大学英语','二教 102']],
        [],
        [['08:00','大学语文','一教 202'],['14:00','程序设计','实验楼 302']]
      ];
      function show(i) {
        for(const b of all('[data-day]')) b.setAttribute('aria-pressed',String(+b.dataset.day===i));
        const rows=courses[i].map(([time,name,where])=>'<div class="class-row"><time>'+time+'</time><b>'+name+'</b><small>'+where+'</small></div>').join('');
        $('.schedule-result').innerHTML='<h4>'+['按周三课表上课','校历标记为假期','周六补周一的课'][i]+'<small>'+courses[i].length+' 门课</small></h4>'+
          (rows||'<div class="rest">'+svg('spark')+'今天没有常规课</div>')+
          '<p>'+['本周没有调休，按原定课程安排。','原周三的三门常规课已隐藏。','原本周六无课，现显示周一的两门课。'][i]+'</p>';
      }
      for(const b of all('[data-day]')) b.onclick=()=>show(+b.dataset.day);
      show(2);
    }
  },
  {
    id:'free',icon:'people',name:'多班空档',heading:'三个班，何时都有空？',
    source:'教务公共查询可以看班级、教室、教师或课程课表。要约一场跨班活动，得先找所有班都没课的时间。',
    plus:'勾选参与班级，查看共同空档如何变化。确定节次后，还能在客户端按教学楼和楼层查找空闲教室。',
    links:['publicQuery','classroomFree'],
    init(panel) {
      const busy=[[1,1,0,0,0,1],[0,1,1,0,0,0],[1,0,0,0,1,1]];
      const labels=['一班','二班','三班'];
      panel.innerHTML='<h4>周三 · 班级课表</h4><div class="classes">'+labels.map((l,i)=>'<label><input type="checkbox" checked value="'+i+'">'+l+'</label>').join('')+'</div><div class="free-chart" aria-live="polite"></div>';
      const inputs=all('.classes input');
      function drawFree() {
        const selected=inputs.filter(b=>b.checked).map(b=>+b.value);
        const free=busy[0].map((_,i)=>selected.every(j=>!busy[j][i]));
        const periods=free.flatMap((v,i)=>v?[i+1]:[]);
        $('.free-chart').innerHTML='<div class="timetable"><b>节次</b>'+free.map((_,i)=>'<b>'+(i+1)+'</b>').join('')+
          selected.map(j=>'<b>'+labels[j]+'</b>'+busy[j].map(v=>'<span class="'+(v?'busy':'')+'">'+(v?'课':'空')+'</span>').join('')).join('')+'</div>'+
          (selected.length?result('共同无课时段','第 '+periods.join('、')+' 节','示例仅取前六节，未计入临时安排。'):'<p>请至少选择一个班级。</p>');
      }
      inputs.forEach(b=>b.onchange=drawFree);
      drawFree();
    }
  },
  {
    id:'score',icon:'pen',name:'期末目标',heading:'期末要考多少分？',
    source:'教务系统记录已经发布的成绩。还没结课时，可以根据课程评分说明，提前算算目标总评离自己有多远。',
    plus:'设置平时成绩、占比和目标。客户端还能细分考勤与作业，带入有明确权重的学习通作业均分，并估算学分加权。',
    links:['scoreEstimate','grade','chaoxing'],
    init(panel) {
      panel.innerHTML=field('usual-score','平时成绩',90)+field('usual-weight','平时占比',40,90,5)+field('target-score','目标总评',85)+'<div id="needed" aria-live="polite"></div>';
      function calc() {
        const a=number('usual-score'), w=number('usual-weight','%'), b=number('target-score');
        const min=Math.ceil((b*100-a*w)*100/(100-w))/100;
        $('#needed').innerHTML=result('期末至少需要',Math.max(0,min).toFixed(2)+' 分',min>100?'超过满分，按当前权重无法达标。':min<=0?'平时分已达目标，另请核对考试要求。':'（'+b+' − '+a+' × '+w+'%） ÷ '+(100-w)+'% ，向上取至两位小数。');
      }
      panel.oninput=calc;calc();
    }
  },
  {
    id:'evaluation',icon:'spark',name:'五育综测',heading:'哪一项最影响总分？',
    source:'学校按评定办法认定学年表现，课程、志愿活动和证明材料来自不同记录。',
    plus:'拖动五项模拟得分，看各自的加权贡献。这里固定一组示例权重，客户端中还可改权重、按学年带入记录和查看计分依据。',
    links:['zongce','volunteer','materials'],
    init(panel) {
      const weights=[20,35,15,15,15];
      panel.innerHTML=['德育','智育','体育','美育','劳育'].map((l,i)=>field('m'+i,l+' · '+weights[i]+'%',[90,88,84,92,88][i])).join('')+'<div id="sum" aria-live="polite"></div>';
      function calc() {
        const parts=weights.map((w,i)=>number('m'+i)*w/100);
        $('#sum').innerHTML=result('五育总评 · 试算',parts.reduce((a,b)=>a+b,0).toFixed(2)+' 分',parts.map(n=>n.toFixed(2)).join(' + '));
      }
      panel.oninput=calc;calc();
    }
  },
  {
    id:'bonus',icon:'trophy',name:'推免加分',heading:'两项竞赛，能加两次吗？',
    source:'项目收录的 2024 年修订办法规定，每类附加分只取一项，合计最高 10 分。正式认定仍需查阅当年文件。',
    plus:'勾选模拟记录，观察同类取最高与总分封顶。这里用已折算的分数举例，客户端还会考虑获奖日期和队内排名。',
    links:['recommendation','competitionAward','rules'],
    init(panel) {
      const items=[['竞赛 A',7],['竞赛 B',5],['专利项目',3],['综合项目',2]];
      panel.innerHTML='<h4>已折算的附加分</h4>'+items.map(([label,n],i)=>'<label class="award"><input type="checkbox" checked value="'+n+'">'+label+'<small id="mark'+i+'"></small><b>+'+n+'</b></label>').join('')+'<div id="bonus-total" aria-live="polite"></div>';
      function calc() {
        const list=all('.award input').map(b=>b.checked?+b.value:0);
        const total=Math.max(list[0],list[1])+list[2]+list[3];
        list.forEach((n,i)=>$('#mark'+i).textContent=!n?'未选':i===1&&list[0]?'同类较低':'计入');
        $('#bonus-total').innerHTML=result('附加分合计',Math.min(10,total)+' 分','同类取最高后 '+total+' 分'+(total>10?'，超过上限，按 10 分计。':'，未超过 10 分上限。'));
      }
      panel.oninput=calc;calc();
    }
  },
  {
    id:'aa',icon:'wallet',name:'AA 算账',heading:'两个人垫付，三个人怎么分？',
    source:'聚餐和出行是个人记账场景。不同的人垫钱，参加每笔消费的人也不一定相同。',
    plus:'三人共进晚餐，同学甲先付餐费，同学乙再付车费。试着切换同学丙是否乘车，结算建议会按参与情况变化。',
    links:['aa'],
    init(panel) {
      panel.innerHTML=field('food','甲垫付餐费',150,300,6,60)+field('cab','乙垫付车费',36,120,6,6)+'<label class="award"><input id="ride" type="checkbox" checked>丙也参与分摊车费</label><div id="settle" aria-live="polite"></div>';
      function calc() {
        const food=number('food',' 元'),cab=number('cab',' 元'),ride=$('#ride').checked;
        const share=cab/(ride?3:2);
        const net=[food*2/3-share,cab-food/3-share,-food/3-(ride?share:0)];
        const names=['甲','乙','丙'];
        const lines=[];
        while(Math.max(...net)>0) {
          const a=net.indexOf(Math.min(...net)),b=net.indexOf(Math.max(...net));
          const n=Math.min(-net[a],net[b]);
          lines.push(names[a]+' → '+names[b]+'　¥ '+n);
          net[a]+=n;net[b]-=n;
        }
        $('#settle').innerHTML=result('结算建议',lines.join('<br>'),'餐费每人 '+food/3+' 元，乘车人每人 '+share+' 元。仅展示建议，不执行转账。');
      }
      panel.oninput=calc;calc();
    }
  }
];
function showDemo(demo) {
  for (const button of all('[data-demo]')) button.setAttribute('aria-pressed',String(button.dataset.demo===demo.id));
  lab.innerHTML='<div class="story"><div class="label">'+svg(demo.icon)+' '+demo.name+'</div><h3>'+demo.heading+'</h3><p>'+demo.source+'</p><p>'+demo.plus+'</p><div class="connect"></div></div><section class="panel" aria-label="'+demo.name+'演示"></section>';
  for(const key of demo.links) $('.story .connect').append(guide(key));
  demo.init($('.panel'));
  const intro = document.createElement('div');
  intro.className = 'demo-heading';
  intro.append($('.story .label'),$('.story h3'));
  lab.prepend(intro);
}
for (const demo of demos) {
  const b=document.createElement('button');
  b.dataset.demo=demo.id;
  b.setAttribute('aria-controls','lab');
  b.innerHTML=svg(demo.icon)+demo.name;
  b.onclick=()=>showDemo(demo);
  $('.switches').append(b);
}
showDemo(demos[location.hash==='#scenarios'?2:0]);

const originalCourses = $('#phone-list').innerHTML;
const previews = {
  study:['待办作业','2 项待交',['今天','阅读练习','22:00'],['明天','函数与极限','18:00'],['已交','供需分析','待批阅']],
  grade:['学期成绩','加权 88.00',['3 学分','高等数学','92 分'],['2 学分','大学英语','85 分'],['3 学分','微观经济学','86 分']],
  life:['校园数据','本学年',['宿舍','剩余电量','42.6 度'],['网络','账户余额','35 元'],['志愿','服务时长','26 小时']]
};
const shortcuts=all('[data-phone]');
for(const b of shortcuts) b.onclick=()=>{
  for(const other of shortcuts) other.setAttribute('aria-pressed',String(b===other));
  const list=$('#phone-list');
  if(b.dataset.phone==='courses') list.innerHTML=originalCourses;
  else {
    const [heading,summary,...rows]=previews[b.dataset.phone];
    list.innerHTML='<div class="today">'+heading+'<small>'+summary+'</small></div>'+
      rows.map(([a,name,c],i)=>'<div class="line '+(i===1?'current':'')+'"><i></i>'+a+'<b>'+name+'</b><span>'+c+'</span></div>').join('');
  }
  if(!matchMedia('(prefers-reduced-motion: reduce)').matches)
    list.animate([{opacity:.2,transform:'translateY(6px)'},{opacity:1,transform:'none'}],{duration:250});
};
