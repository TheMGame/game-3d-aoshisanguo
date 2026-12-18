shader_type spatial;
render_mode cull_disabled;
uniform vec3 stone : source_color = vec3(0.43,0.42,0.39);
varying float deck;
void vertex(){deck=abs(NORMAL.y);}
float hash(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
void fragment(){
	vec2 p=UV;
	vec2 brick=mix(vec2(0.67,0.27),vec2(1.15,0.62),step(0.85,deck));
	vec2 cell=p/brick;
	cell.x+=0.5*mod(floor(cell.y),2.0);
	vec2 f=fract(cell);
	vec2 edge=min(f,1.0-f)*brick;
	float d=min(edge.x,edge.y);
	float width=clamp(fwidth(d),0.003,0.03);
	float joint=smoothstep(0.009-width,0.023+width,d);
	float fleck=hash(floor(p*48.0));
	ALBEDO=stone*(0.61+0.39*joint)*(0.85+0.26*hash(floor(cell))+0.075*fleck);
	ROUGHNESS=0.95;
}
