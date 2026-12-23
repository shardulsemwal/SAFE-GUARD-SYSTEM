import { Router } from 'express';

const healthRouter = Router();

healthRouter.get('/', (_request, response) => {
  response.status(200).json({
    service: 'safeguard-api',
    status: 'ok',
  });
});

export default healthRouter;
