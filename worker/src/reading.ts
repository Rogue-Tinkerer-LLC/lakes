/** One reading of a gauge. The time is in whole seconds since 1970, as every time here is. */
export interface Reading {
	time: number;
	feet: number;
}
