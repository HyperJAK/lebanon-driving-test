// Question banks. Format: { q, a: correct answer, w: [wrong answers] (optional), sign: 'type' (optional) }.
// When `w` is missing, wrong answers are taken from other questions in the same bank.
import { SIGNS } from '../signs.js';

// Show Me / Tell Me (topics from yalladriveapp.com/practical-questions, answers paraphrased)
export const SHOW_ME = [
  { q: 'What does the battery charge warning light indicate?', a: 'The battery is not being charged properly (charging system fault)' },
  { q: 'What does the engine oil warning light indicate?', a: 'Oil pressure is too low: stop safely and check the oil' },
  { q: 'What does the parking brake indicator show?', a: 'The handbrake is engaged (or brake fluid is low)' },
  { q: 'What does the ABS warning light indicate?', a: 'A fault in the anti-lock braking system' },
  { q: 'How do you switch on the hazard lights?', a: 'Press the red triangle button on the dashboard' },
  { q: 'What does the tachometer show?', a: 'Engine speed in revolutions per minute (RPM)' },
  { q: 'What does the speedometer show?', a: 'The current speed of the vehicle in km/h' },
  { q: 'What does the fuel gauge show?', a: 'How much fuel is left, with a warning when low' },
  { q: 'What does the odometer show?', a: 'The total distance the car has travelled' },
  { q: 'How can you visually check the battery condition?', a: 'Look at the battery\'s colour indicator window (e.g. green = good)' },
  { q: 'How do you clean the windscreen?', a: 'Use the washer control to spray fluid and run the wipers' },
  { q: 'How do you turn on the road lights and emergency lights?', a: 'Light switch for the headlights, hazard button for flashing lights' },
  { q: 'How do you adjust the headrest?', a: 'Raise or lower it so its top is level with the top of your head' },
  { q: 'How do you adjust the driver\'s seat?', a: 'Use the levers so you reach the pedals and wheel comfortably' },
  { q: 'How do you adjust the mirrors?', a: 'Set them with the controls for a clear view behind and to the sides' },
  { q: 'How do you activate the child lock?', a: 'Engage the switch on the rear door edge so it can\'t open from inside' },
  { q: 'Where is the tyre manufacturing date?', a: 'On the sidewall DOT code: last four digits = week and year' },
  { q: 'Where do you find the recommended tyre pressure?', a: 'On the label in the driver\'s door frame, fuel flap or manual' },
  { q: 'Where do you find the correct engine oil type?', a: 'In the owner\'s manual, sometimes on the oil filler cap' },
  { q: 'How do you check the brake lights work?', a: 'Press the brake and have someone check, or look at a reflection behind' },
  { q: 'How do you check the tread depth of a tyre?', a: 'Check the grooves are above 1.6 mm and wear indicators aren\'t level' },
  { q: 'How do you check wheel alignment / balanced steering?', a: 'On a straight road with the wheel centred the car shouldn\'t pull aside' },
  { q: 'What should you do if a tyre bursts while driving?', a: 'Hold the wheel firmly, no sudden braking, slow down, signal, pull over' },
  { q: 'How do you check the seatbelt works?', a: 'Pull it out fully, check for damage, tug sharply to test the lock' },
  { q: 'How do you check the engine oil level?', a: 'Dipstick, engine cold, car level: oil between MIN and MAX' },
  { q: 'How do you check the brake fluid level?', a: 'At the reservoir in the engine bay: between MIN and MAX' },
  { q: 'How do you check the coolant level?', a: 'At the coolant reservoir with the engine cold: between MIN and MAX' },
  { q: 'How do you check the washer fluid level?', a: 'Open the bonnet, check the washer reservoir, refill if low' },
  { q: 'How do you check tyre pressure?', a: 'With a pressure gauge, compared to the manufacturer\'s figure' },
  { q: 'How do you keep a safe distance from the car ahead?', a: 'Two-second rule: pass a fixed point at least 2 s after the car in front' },
];

// Theory (original practice questions on general and Lebanese road rules)
export const THEORY = [
  { q: 'On which side of the road do you drive in Lebanon?', a: 'On the right', w: ['On the left', 'Either side if the road is clear', 'In the middle on narrow roads'] },
  { q: 'Who must wear a seatbelt?', a: 'The driver and every passenger', w: ['Only the driver', 'Only front-seat occupants', 'Only on highways'] },
  { q: 'You may use a hand-held mobile phone while driving…', a: 'Never: only hands-free, and pull over for anything else', w: ['At red lights', 'Below 30 km/h', 'To read messages only'] },
  { q: 'At an intersection with no signs or signals, priority goes to…', a: 'Vehicles coming from your right', w: ['Vehicles coming from your left', 'The bigger vehicle', 'Whoever arrives fastest'] },
  { q: 'A roundabout entry has a "give way" sign. Who has priority?', a: 'Traffic already circulating in the roundabout', w: ['Vehicles entering', 'Vehicles on the widest road', 'Whoever honks first'] },
  { q: 'The traffic light turns amber as you approach. You should…', a: 'Stop, unless you are so close that stopping would be unsafe', w: ['Speed up to pass', 'Always stop immediately, even braking hard', 'Sound the horn and continue'] },
  { q: 'A flashing amber traffic light means…', a: 'Proceed with caution and give way according to priority rules', w: ['Stop and wait for green', 'The light is broken, ignore it', 'You have absolute priority'] },
  { q: 'What does a solid white line in the centre of the road mean?', a: 'Do not cross or straddle it', w: ['Crossing allowed to overtake', 'Bus lane', 'Parking allowed alongside'] },
  { q: 'On which side should you normally overtake?', a: 'On the left', w: ['On the right', 'Whichever side is free', 'Only on the hard shoulder'] },
  { q: 'An ambulance with siren and lights approaches from behind. You should…', a: 'Move to the right and slow down or stop to let it pass', w: ['Speed up to stay ahead', 'Stop in the middle of the lane', 'Ignore it if you have green'] },
  { q: 'A pedestrian is waiting to cross at a zebra crossing. You must…', a: 'Slow down and stop to let them cross', w: ['Honk so they wait', 'Continue if you have priority', 'Overtake the car that stopped for them'] },
  { q: 'When should you use your hazard warning lights?', a: 'When your car is stopped and causing a danger, or in an emergency', w: ['When parking illegally', 'When driving in rain', 'To thank other drivers'] },
  { q: 'What is the two-second rule?', a: 'Keep at least 2 seconds behind the vehicle ahead', w: ['Look at mirrors every 2 seconds', 'Signal 2 seconds before braking', 'Stop 2 seconds at STOP signs only'] },
  { q: 'In rain, your following distance should…', a: 'At least double', w: ['Stay the same', 'Be halved', 'Not matter with ABS'] },
  { q: 'When must you dip your headlights (low beam)?', a: 'When meeting or following other vehicles', w: ['Only in towns', 'Never at night', 'Only in fog'] },
  { q: 'Before moving off from the kerb you should…', a: 'Check mirrors and blind spot, then signal', w: ['Sound the horn', 'Only look in the interior mirror', 'Accelerate quickly'] },
  { q: 'What should you do at a STOP sign?', a: 'Stop completely at the line and give way before going', w: ['Slow down and roll through if clear', 'Stop only if a car is coming', 'Flash your lights and go'] },
  { q: 'Driving under the influence of alcohol…', a: 'Is forbidden above the legal limit and seriously increases risk', w: ['Is fine after coffee', 'Is allowed for experienced drivers', 'Only matters at night'] },
  { q: 'When you feel tired on a long drive you should…', a: 'Stop in a safe place and rest', w: ['Open the window and keep going', 'Drive faster to arrive sooner', 'Turn up the music'] },
  { q: 'On a steep downhill road you should…', a: 'Use a low gear and control speed', w: ['Use neutral to save fuel', 'Keep your foot on the brake all the way', 'Switch off the engine'] },
  { q: 'The horn should be used…', a: 'Only to warn of danger', w: ['To greet friends', 'To hurry the car in front', 'Near hospitals to warn patients'] },
  { q: 'Children in a car should…', a: 'Use a suitable child seat or restraint, ideally in the back', w: ['Sit on an adult\'s lap', 'Sit in front so you can watch them', 'Not need a belt on short trips'] },
  { q: 'At a red light with a police officer waving you through, you…', a: 'Follow the officer\'s instructions', w: ['Wait for green', 'Reverse', 'Honk to ask'] },
  { q: 'Who has priority at a junction when you turn left?', a: 'Oncoming traffic going straight or turning right', w: ['You, because you signalled', 'Whoever is faster', 'Nobody'] },
  { q: 'Where is it forbidden to overtake?', a: 'Before bends, hill crests, junctions and pedestrian crossings', w: ['On straight roads', 'On highways', 'When the car ahead is slow'] },
  { q: 'Your tyre bursts at speed. You should first…', a: 'Hold the wheel firmly and avoid sudden braking', w: ['Brake as hard as possible', 'Steer sharply to the shoulder', 'Switch off the engine'] },
  { q: 'When joining a highway from a slip road you should…', a: 'Match the traffic speed, signal and merge into a safe gap', w: ['Stop at the end of the slip road', 'Merge slowly so others notice you', 'Use the hard shoulder'] },
  { q: 'What is the hard shoulder on a highway for?', a: 'Emergencies and breakdowns only', w: ['Overtaking', 'Slow vehicles', 'Taxis picking up passengers'] },
  { q: 'Before changing lanes you must…', a: 'Check mirrors and blind spot and signal', w: ['Only signal', 'Only check the interior mirror', 'Sound the horn'] },
  { q: 'Parking on a pedestrian crossing is…', a: 'Forbidden', w: ['Allowed for 5 minutes', 'Allowed with hazards on', 'Allowed at night'] },
  { q: 'The car ahead indicates and slows down. You should…', a: 'Slow down and keep a safe distance', w: ['Overtake on the right', 'Flash your lights', 'Honk'] },
  { q: 'At night, a vehicle coming towards you has high beam on. You should…', a: 'Slow down and look towards the right edge of the road', w: ['Flash your high beam back', 'Stare at its lights', 'Speed up to pass quickly'] },
  { q: 'Before starting the engine of an automatic car, the gear should be in…', a: 'P (or N) with the brake pressed', w: ['D', 'R', 'Any gear'] },
  { q: 'What must you carry when driving?', a: 'Your licence, registration (mécanique) and insurance documents', w: ['Only your ID card', 'Nothing if the car is yours', 'Only the insurance'] },
  { q: 'A motorcyclist must…', a: 'Wear a helmet', w: ['Wear a helmet only on highways', 'Ride on the pavement in traffic', 'Carry a passenger without a helmet'] },
  { q: 'Fog reduces visibility a lot. You should…', a: 'Use dipped headlights / fog lights and slow down', w: ['Use high beam', 'Use hazard lights while driving fast', 'Follow the car ahead closely to see'] },
];

// Sign questions are generated from SIGNS
export const SIGN_QUESTIONS = Object.entries(SIGNS).map(([type, s]) => ({ sign: type, q: 'What does this sign mean?', a: s.meaning, pool: 'signs' }));

// Builds 4 shuffled options for a question
export function options(item, bank) {
  let wrong = item.w;
  if (!wrong) wrong = bank.filter(o => o !== item && o.a !== item.a).sort(() => Math.random() - 0.5).slice(0, 3).map(o => o.a);
  return [item.a, ...wrong.slice(0, 3)].sort(() => Math.random() - 0.5);
}

// Theory exam = mix of rules and signs
export function theoryExam(n = 30) {
  const signs = [...SIGN_QUESTIONS].sort(() => Math.random() - 0.5).slice(0, Math.round(n / 3));
  const rules = [...THEORY].sort(() => Math.random() - 0.5).slice(0, n - signs.length);
  return [...rules, ...signs].sort(() => Math.random() - 0.5);
}
