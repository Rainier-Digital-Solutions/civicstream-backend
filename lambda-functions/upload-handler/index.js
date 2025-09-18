const AWS = require('aws-sdk');

// Initialize AWS services
const s3 = new AWS.S3();
const sqs = new AWS.SQS();

exports.handler = async (event) => {
    console.log('Received event:', JSON.stringify(event, null, 2));
    
    // Handle CORS preflight OPTIONS request
    if (event.httpMethod === 'OPTIONS') {
        return {
            statusCode: 200,
            headers: {
                'Access-Control-Allow-Origin': '*',
                'Access-Control-Allow-Headers': 'Content-Type,X-Amz-Date,Authorization,X-Api-Key,X-Amz-Security-Token',
                'Access-Control-Allow-Methods': 'POST,OPTIONS'
            },
            body: ''
        };
    }
    
    try {
        // Parse the request body
        let body;
        if (event.body) {
            body = typeof event.body === 'string' ? JSON.parse(event.body) : event.body;
        } else {
            body = event;
        }
        
        console.log('Parsed body:', JSON.stringify(body, null, 2));
        
        const { action, fileName, fileType, fileSize, submissionData } = body;
        
        if (action === 'get-upload-url') {
            // Generate presigned URL for S3 upload
            return await generatePresignedUploadUrl(fileName, fileType, fileSize);
        } else if (action === 'process-file') {
            // Trigger processing after successful upload
            return await triggerFileProcessing(submissionData);
        } else {
            return {
                statusCode: 400,
                headers: {
                    'Content-Type': 'application/json',
                    'Access-Control-Allow-Origin': '*'
                },
                body: JSON.stringify({
                    success: false,
                    error: 'Invalid action. Must be "get-upload-url" or "process-file"'
                })
            };
        }
    } catch (error) {
        console.error('Error processing request:', error);
        
        return {
            statusCode: 500,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'Internal server error: ' + error.message,
                requestId: event.requestContext?.requestId || 'unknown'
            })
        };
    }
};

async function generatePresignedUploadUrl(fileName, fileType, fileSize) {
    console.log(`Generating presigned URL for file: ${fileName}, type: ${fileType}, size: ${fileSize}`);
    
    // Validate file type
    if (fileType !== 'application/pdf') {
        return {
            statusCode: 400,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'Only PDF files are allowed'
            })
        };
    }
    
    // Validate file size (50MB limit)
    const maxSizeBytes = 50 * 1024 * 1024; // 50MB
    if (fileSize > maxSizeBytes) {
        return {
            statusCode: 400,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'File size exceeds 50MB limit'
            })
        };
    }
    
    // Generate unique submission ID and S3 key
    const submissionId = `submission-${Date.now()}-${Math.random().toString(36).substring(7)}`;
    const s3Key = `plans/${submissionId}/${fileName}`;
    
    try {
        // Generate presigned URL for PUT operation
        const presignedUrl = await s3.getSignedUrlPromise('putObject', {
            Bucket: process.env.S3_BUCKET_NAME,
            Key: s3Key,
            ContentType: fileType,
            Expires: 300, // URL expires in 5 minutes
            Metadata: {
                submissionId: submissionId,
                originalFileName: fileName
            }
        });
        
        console.log(`Generated presigned URL for submission: ${submissionId}`);
        
        return {
            statusCode: 200,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: true,
                uploadUrl: presignedUrl,
                submissionId: submissionId,
                s3Key: s3Key,
                expiresIn: 300
            })
        };
    } catch (error) {
        console.error('Error generating presigned URL:', error);
        throw new Error('Failed to generate upload URL: ' + error.message);
    }
}

async function triggerFileProcessing(submissionData) {
    console.log('Triggering file processing for submission:', submissionData.submissionId);
    
    const { 
        submissionId,
        s3Key,
        fileName,
        submitterEmail, 
        cityPlannerEmail,
        address, 
        parcelNumber, 
        city, 
        county, 
        projectSummary 
    } = submissionData;
    
    // Validate required fields
    if (!submissionId || !s3Key || !fileName || !submitterEmail || !address) {
        return {
            statusCode: 400,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'Missing required fields: submissionId, s3Key, fileName, submitterEmail, address'
            })
        };
    }
    
    // Verify file exists in S3
    try {
        await s3.headObject({
            Bucket: process.env.S3_BUCKET_NAME,
            Key: s3Key
        }).promise();
        console.log(`Verified file exists in S3: ${s3Key}`);
    } catch (error) {
        console.error('File not found in S3:', error);
        return {
            statusCode: 400,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: false,
                error: 'File not found in S3. Please re-upload the file.'
            })
        };
    }
    
    // Prepare message for SQS processing queue
    const message = {
        submissionId,
        s3Key,
        fileName,
        submitterEmail,
        cityPlannerEmail: cityPlannerEmail || 'planner@civicstream.com',
        projectDetails: {
            address,
            parcelNumber,
            city,
            county,
            projectSummary: projectSummary || ''
        },
        timestamp: new Date().toISOString()
    };
    
    try {
        // Send message to SQS for processing
        console.log(`Sending message to SQS for submission: ${submissionId}`);
        
        await sqs.sendMessage({
            QueueUrl: process.env.SQS_QUEUE_URL,
            MessageBody: JSON.stringify(message),
            MessageAttributes: {
                submissionId: {
                    DataType: 'String',
                    StringValue: submissionId
                },
                submitterEmail: {
                    DataType: 'String',
                    StringValue: submitterEmail
                }
            }
        }).promise();
        
        console.log(`Message sent to SQS for submission: ${submissionId}`);
        
        return {
            statusCode: 200,
            headers: {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            body: JSON.stringify({
                success: true,
                message: 'Plan submitted successfully. You will receive results via email when processing is complete.',
                submissionId,
                estimatedProcessingTime: '3-5 minutes'
            })
        };
    } catch (error) {
        console.error('Error sending message to SQS:', error);
        throw new Error('Failed to queue plan for processing: ' + error.message);
    }
}