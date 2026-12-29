import { Test, TestingModule } from '@nestjs/testing';
import { DataSource } from 'typeorm';
import { AppController } from './app.controller';
import { AppService } from './app.service';

describe('AppController', () => {
  let appController: AppController;
  let module: TestingModule;
  let dataSource: { query: jest.Mock };

  beforeEach(async () => {
    dataSource = { query: jest.fn().mockResolvedValue([{ '?column?': 1 }]) };
    module = await Test.createTestingModule({
      controllers: [AppController],
      providers: [AppService, { provide: DataSource, useValue: dataSource }],
    }).compile();

    appController = module.get<AppController>(AppController);
  });

  afterEach(async () => {
    await module?.close();
    jest.restoreAllMocks();
  });

  describe('getHello', () => {
    it('should return "Hello World!"', () => {
      expect(appController.getHello()).toBe('Hello World!');
    });
  });

  describe('checkDB', () => {
    it('reports a successful database query without exposing connection options', async () => {
      await expect(appController.checkDB()).resolves.toEqual({
        connected: true,
      });
      expect(dataSource.query).toHaveBeenCalledWith('SELECT 1');
    });

    it('reports a failed database query without exposing error details', async () => {
      dataSource.query.mockRejectedValueOnce(
        new Error('synthetic-secret-error'),
      );
      await expect(appController.checkDB()).resolves.toEqual({
        connected: false,
      });
    });
  });
});
