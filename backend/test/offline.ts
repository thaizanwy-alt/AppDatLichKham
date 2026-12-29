import { DataSource } from 'typeorm';
// Never initialized. Tests override only the operations expected by each scenario.
export const offline = (database = 'unit_test') =>
  new DataSource({ type: 'postgres', database });
export const mockQuery = () =>
  jest.fn<Promise<unknown[]>, [string, unknown[]?]>();
