import {
  polishedStorySchema,
  storyInputSchema,
  type PolishedStory,
  type StoryInput,
} from './schemas.js';

export type StoryGenerator = (input: StoryInput) => Promise<unknown>;

export class StoryService {
  constructor(private readonly generate: StoryGenerator) {}

  async polish(input: StoryInput): Promise<PolishedStory> {
    const source = storyInputSchema.parse({ ...input });
    return polishedStorySchema.parse(await this.generate(source));
  }
}
