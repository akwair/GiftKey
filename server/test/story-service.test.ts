import assert from 'node:assert/strict';
import test from 'node:test';

import { StoryService } from '../src/story-service.js';

test('returns a separate polished draft without mutating the source', async () => {
  const source = { title: '送给妈妈', body: '妈妈收到花很开心。', tone: '温暖克制' };
  const service = new StoryService(async () => ({
    title: '花开时，她笑了',
    body: '她接过花束时没有说很多话，只是笑了很久。',
  }));

  const result = await service.polish(source);

  assert.equal(source.title, '送给妈妈');
  assert.equal(result.title, '花开时，她笑了');
  assert.notEqual(result.body, source.body);
});
