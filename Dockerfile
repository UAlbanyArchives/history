FROM ruby:3.4-slim-bookworm AS builder

ENV RAILS_ENV=production

# Install dependencies
RUN apt-get update -qq && apt-get install -y build-essential apt-utils git cron curl nodejs pkg-config libyaml-dev
# The regular apt install yarn isn't as up to date as we need
RUN curl -fsSL https://dl.yarnpkg.com/debian/pubkey.gpg | apt-key add - && \
    echo "deb https://dl.yarnpkg.com/debian/ stable main" | tee /etc/apt/sources.list.d/yarn.list && \
    apt-get update && \
    apt-get install -y yarn

# Add crontab file in the cron directory
COPY ./config/history-cron /etc/cron.d/history-cron

# Give execution rights on the cron job
RUN chmod 0644 /etc/cron.d/history-cron

# Apply cron job to clean up the db
RUN crontab /etc/cron.d/history-cron

# Install bundler
RUN gem install bundler

# Copy application code
COPY . /app

WORKDIR /app

# Install gems
RUN bundle install && \
    bundle exec ruby -rbundler/setup -e "Bundler.load.specs.each(&:full_gem_path)"

# Use build secret for master key
RUN --mount=type=secret,id=master_key \
    mkdir -p /app/config && \
    cp /run/secrets/master_key /app/config/master.key && \
    RAILS_ENV=production MASTER_KEY=$(cat /app/config/master.key) bundle exec rails assets:precompile && \
    rm /app/config/master.key

# Final image
FROM ruby:3.4-slim-bookworm

# Install dependencies
RUN apt-get update -qq && \
    apt-get install -y \
      ca-certificates \
      build-essential \
      apt-utils \
      git \
      cron \
      pkg-config \
      libyaml-dev \
      curl && \
    update-ca-certificates && \
    rm -rf /var/lib/apt/lists/*

# The regular apt install yarn isn't as up to date as we need
RUN curl -fsSL https://dl.yarnpkg.com/debian/pubkey.gpg | apt-key add - && \
    echo "deb https://dl.yarnpkg.com/debian/ stable main" | tee /etc/apt/sources.list.d/yarn.list && \
    apt-get update && \
    apt-get install -y yarn

# Install bundler
RUN gem install bundler

# Copy application code from the builder stage and install gems
COPY --from=builder /app /app
WORKDIR /app
RUN bundle install

# Expose port 3000
ARG DEFAULT_PORT 3000
EXPOSE ${DEFAULT_PORT}

# Copy the entrypoint script
COPY entrypoint.sh /usr/bin/entrypoint.sh
RUN chmod +x /usr/bin/entrypoint.sh

# Ensure pids exists so Puma can run
RUN mkdir -p /app/tmp/pids

# Start cron and Rails server
CMD ["sh", "-c", "cron && /usr/bin/entrypoint.sh"]
