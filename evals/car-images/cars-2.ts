// Round two: cars Gemini hasn't drawn for us, none with reference photos.
const car = (year: number, make: string, model: string, trim: string, body_style: string, color_name: string, cab = "") => ({
  real_car: true, year, make, model, trim, body_style, color_name, cab, generation: "", look_from: null, look_to: null,
  color_rgb: null as number[] | null, paint_code: null, color_source: "model", shades: [],
});
export const CARS2: Record<string, ReturnType<typeof car>> = {
  "camry-2019": car(2019, "Toyota", "Camry", "SE", "Sedan", "Celestial Silver Metallic"),
  "civic-2016": car(2016, "Honda", "Civic", "EX", "Sedan", "Rallye Red"),
  "outback-2021": car(2021, "Subaru", "Outback", "Premium", "Wagon", "Autumn Green Metallic"),
  "model3-2020": car(2020, "Tesla", "Model 3", "Long Range", "Sedan", "Deep Blue Metallic"),
  "wrangler-2017": car(2017, "Jeep", "Wrangler Unlimited", "Sahara", "SUV", "Firecracker Red"),
  "ram-2019": car(2019, "Ram", "1500", "Big Horn", "Truck", "Granite Crystal Metallic", "Crew Cab"),
  "cx5-2018": car(2018, "Mazda", "CX-5", "Grand Touring", "SUV", "Soul Red Crystal Metallic"),
  "ioniq5-2022": car(2022, "Hyundai", "Ioniq 5", "SEL", "SUV", "Digital Teal"),
  "accord-2012": car(2012, "Honda", "Accord", "EX", "Sedan", "Polished Metal Metallic"),
  "c300-2019": car(2019, "Mercedes-Benz", "C-Class", "C 300", "Sedan", "Selenite Grey Metallic"),
};
