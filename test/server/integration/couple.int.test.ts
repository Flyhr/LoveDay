import { randomUUID } from 'node:crypto';
import {
  afterAll,
  beforeAll,
  beforeEach,
  describe,
  expect,
  it,
} from 'vitest';
import {
  integrationEnvironment,
  type IntegrationEnvironment,
} from '../support/integration-env';
import {
  resetTestDatabase,
  truncateAllTables,
} from '../support/database';
import { apiRequest, startTestApp, type TestApp } from '../support/app';
import { seedUserWithSession } from '../support/fixtures';
import { DatabaseService } from '../../../server/src/database/database.service';

const environment = integrationEnvironment as IntegrationEnvironment;

interface CoupleInvitation {
  inviteCode: string;
  expiresAt: string;
}

interface Notebook {
  id: string;
  kind: 'PERSONAL' | 'COUPLE';
  status: 'ACTIVE' | 'ARCHIVED';
  version: number;
  archivedAt: string | null;
}

interface ErrorBody {
  code: string;
}

const describeIntegration =
  integrationEnvironment === null ? describe.skip : describe;

describeIntegration('couple notebook integration', () => {
  let testApp: TestApp;

  beforeAll(async () => {
    await resetTestDatabase(environment);
    testApp = await startTestApp(environment);
  }, 120_000);

  afterAll(async () => {
    await testApp?.app.close();
  });

  beforeEach(async () => {
    await truncateAllTables(environment);
  });

  async function createInvitation(token: string): Promise<CoupleInvitation> {
    const response = await apiRequest<CoupleInvitation>(
      testApp.baseUrl,
      'POST',
      '/couple/invitations',
      { token, idempotencyKey: randomUUID() },
    );
    expect(response.status).toBe(201);
    return response.body;
  }

  async function accept(
    token: string,
    inviteCode: string,
  ): Promise<{ status: number; body: Notebook | ErrorBody }> {
    return apiRequest<Notebook | ErrorBody>(
      testApp.baseUrl,
      'POST',
      '/couple/invitations/accept',
      {
        token,
        idempotencyKey: randomUUID(),
        body: { inviteCode },
      },
    );
  }

  it('creates an invitation and gives both users the couple notebook', async () => {
    const inviter = await seedUserWithSession(testApp.app);
    const invitee = await seedUserWithSession(testApp.app);
    const invitation = await createInvitation(inviter.accessToken);

    const accepted = await accept(invitee.accessToken, invitation.inviteCode);
    expect(accepted.status).toBe(201);
    const notebook = accepted.body as Notebook;
    expect(notebook.kind).toBe('COUPLE');
    expect(notebook.status).toBe('ACTIVE');
    expect(notebook.version).toBe(1);

    const inviterList = await apiRequest<{ items: Notebook[] }>(
      testApp.baseUrl,
      'GET',
      '/notebooks',
      { token: inviter.accessToken },
    );
    expect(inviterList.status).toBe(200);
    expect(inviterList.body.items.map((item) => item.id)).toContain(
      notebook.id,
    );
  });

  it('archives the couple notebook with the current version', async () => {
    const inviter = await seedUserWithSession(testApp.app);
    const invitee = await seedUserWithSession(testApp.app);
    const invitation = await createInvitation(inviter.accessToken);
    const accepted = await accept(invitee.accessToken, invitation.inviteCode);
    const notebook = accepted.body as Notebook;

    const archived = await apiRequest<Notebook>(
      testApp.baseUrl,
      'POST',
      `/notebooks/${notebook.id}/archive?version=1`,
      { token: inviter.accessToken, idempotencyKey: randomUUID() },
    );
    expect(archived.status).toBe(200);
    expect(archived.body.status).toBe('ARCHIVED');
    expect(archived.body.archivedAt).not.toBeNull();
    expect(archived.body.version).toBe(2);
  });

  it('accepts a concurrent invitation exactly once', async () => {
    const inviter = await seedUserWithSession(testApp.app);
    const first = await seedUserWithSession(testApp.app);
    const second = await seedUserWithSession(testApp.app);
    const invitation = await createInvitation(inviter.accessToken);

    const results = await Promise.all([
      accept(first.accessToken, invitation.inviteCode),
      accept(second.accessToken, invitation.inviteCode),
    ]);
    expect(results.map((result) => result.status).sort()).toEqual([201, 404]);
    const rejected = results.find((result) => result.status === 404)!;
    expect((rejected.body as ErrorBody).code).toBe('NOT_FOUND');

    const database = testApp.app.get(DatabaseService).db;
    const coupleNotebooks = await database
      .selectFrom('notebooks')
      .select('id')
      .where('kind', '=', 'COUPLE')
      .execute();
    expect(coupleNotebooks).toHaveLength(1);
    const members = await database
      .selectFrom('notebook_members')
      .select('user_id')
      .where('notebook_id', '=', coupleNotebooks[0]!.id)
      .execute();
    expect(members).toHaveLength(2);
  });
});
