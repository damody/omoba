//! A lane as one axis: how far along its side's public route a point lies.
use super::*;

pub(super) struct Lane { route: Vec<Vec2>, along: Vec<Fixed64> }

impl Lane {
    pub(super) fn new(route:&[Vec2]) -> Self {
        let mut along=vec![Fixed64::ZERO];
        for pair in route.windows(2) {along.push(*along.last().expect("nonempty")+(pair[1]-pair[0]).length());}
        Self {route:route.to_vec(),along}
    }
    pub(super) fn length(&self) -> Fixed64 {*self.along.last().expect("nonempty")}
    /// (progress along the route, distance off it) of the nearest point of the route.
    pub(super) fn locate(&self,at:Vec2) -> (Fixed64,Fixed64) {
        self.route.windows(2).enumerate().map(|(index,pair)| {
            let delta=pair[1]-pair[0];
            let length=delta.length_squared();
            let fraction=if length>Fixed64::ZERO {((at-pair[0]).dot(delta)/length).max(Fixed64::ZERO).min(Fixed64::ONE)} else {Fixed64::ZERO};
            let off=(at-(pair[0]+delta*fraction)).length();
            (self.along[index]+(self.along[index+1]-self.along[index])*fraction,off)
        }).min_by_key(|(along,off)|(off.raw(),along.raw())).unwrap_or((Fixed64::ZERO,Fixed64::ZERO))
    }
    pub(super) fn point(&self,progress:Fixed64) -> Vec2 {
        let progress=progress.max(Fixed64::ZERO).min(self.length());
        let index=self.along.windows(2).position(|pair|progress<=pair[1]).unwrap_or(0);
        let Some(pair)=self.route.get(index..index+2) else {return self.route.first().copied().unwrap_or(Vec2::ZERO);};
        let length=self.along[index+1]-self.along[index];
        if length<=Fixed64::ZERO {return pair[0];}
        pair[0]+(pair[1]-pair[0])*((progress-self.along[index])/length)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_lane_measures_progress_and_gives_the_point_back() {
        let f=Fixed64::from_i32;let p=|x,y|Vec2::new(f(x),f(y));
        let lane=Lane::new(&[p(0,0),p(1000,0),p(1000,1000)]);
        assert_eq!(lane.length(),f(2000));
        let near=|at,along:i32,off:i32|{let (a,o)=lane.locate(at);(a-f(along)).max(f(along)-a)<=f(1) && (o-f(off)).max(f(off)-o)<=f(1)};
        assert!(near(p(400,50),400,50));
        assert!(near(p(900,500),1500,100));
        assert_eq!(lane.point(f(1500)),p(1000,500));
        assert_eq!(lane.point(f(-5)),p(0,0));
        assert_eq!(lane.point(f(9999)),p(1000,1000));
        assert_eq!(Lane::new(&[p(3,4)]).point(f(10)),p(3,4));
    }
}
